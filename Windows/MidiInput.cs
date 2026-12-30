using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
namespace Barline;

// A unidirectional WinMM SysEx input. Never send transport or edit commands to FL.
sealed class MidiInput:IDisposable {
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
    struct Cap { public ushort Manufacturer,Product; public uint Version;[MarshalAs(UnmanagedType.ByValTStr,SizeConst=32)]public string Name;public uint Support; }
    [StructLayout(LayoutKind.Sequential)]
    struct Header {
        public IntPtr Data; public uint Length,Recorded; public UIntPtr User; public uint Flags;public IntPtr Next;public UIntPtr Reserved;
        public uint Offset; public UIntPtr R0,R1,R2,R3,R4,R5,R6,R7;
    }
    delegate void Handler(IntPtr input,uint message,UIntPtr instance,IntPtr first,UIntPtr second);
    [DllImport("winmm.dll")]static extern uint midiInGetNumDevs();
    [DllImport("winmm.dll",CharSet=CharSet.Unicode)]static extern uint midiInGetDevCapsW(UIntPtr id,out Cap caps,uint size);
    [DllImport("winmm.dll")]static extern uint midiInOpen(out IntPtr input,uint device,Handler callback,UIntPtr instance,uint flags);
    [DllImport("winmm.dll")]static extern uint midiInPrepareHeader(IntPtr h,IntPtr hdr,uint size);
    [DllImport("winmm.dll")]static extern uint midiInUnprepareHeader(IntPtr h,IntPtr hdr,uint size);
    [DllImport("winmm.dll")]static extern uint midiInAddBuffer(IntPtr h,IntPtr hdr,uint size);
    [DllImport("winmm.dll")]static extern uint midiInStart(IntPtr h);
    [DllImport("winmm.dll")]static extern uint midiInReset(IntPtr h);
    [DllImport("winmm.dll")]static extern uint midiInClose(IntPtr h);
    public sealed record Position(double Bpm,double Start,double Beats,int Meter,bool Song,DateTime Arrived);
    public Position Range{get;private set;}
    public bool Opened=>handle!=IntPtr.Zero;
    IntPtr handle,header,data;
    Handler handler;
    uint len=(uint)Marshal.SizeOf<Header>();
    bool prepared;
    int epoch;
    public void Connect(){
        Dispose();
        uint total=midiInGetNumDevs(),i=0;
        for(;i<total;i++)if(midiInGetDevCapsW((UIntPtr)i,out var caps,(uint)Marshal.SizeOf<Cap>())==0&&caps.Name.StartsWith("Barline Return",StringComparison.OrdinalIgnoreCase))break;
        if(i==total)throw new Exception("Create a virtual MIDI output from FL named Barline Return. Or set a manual range.");
        handler=Received;
        if(midiInOpen(out handle,i,handler,UIntPtr.Zero,0x30000)!=0){handle=IntPtr.Zero;throw new Exception("The Barline Return port is in use.");}
        data=Marshal.AllocHGlobal(512);header=Marshal.AllocHGlobal((int)len);
        Marshal.StructureToPtr(new Header{Data=data,Length=512},header,false);
        prepared=midiInPrepareHeader(handle,header,len)==0;
        if(!prepared||midiInAddBuffer(handle,header,len)!=0||midiInStart(handle)!=0){Dispose();throw new Exception("MIDI input could not start.");}
    }
    void Received(IntPtr input,uint message,UIntPtr instance,IntPtr first,UIntPtr second){
        if((message!=0x3c4&&message!=0x3c6)||first==IntPtr.Zero)return;
        var app=Application.Current;
        if(app==null)return;
        int stamp=epoch;
        app.Dispatcher.InvokeAsync(()=>{
            if(!Opened||stamp!=epoch||first!=header||handle!=input)return;
            var h=Marshal.PtrToStructure<Header>(header);
            try{
                if(h.Recorded<12||h.Recorded>160||message!=0x3c4)return;
                var bytes=new byte[h.Recorded];Marshal.Copy(h.Data,bytes,0,bytes.Length);
                if(bytes[0]!=240||bytes[1]!=125||bytes[^1]!=247)return;
                var parts=Encoding.ASCII.GetString(bytes,2,bytes.Length-3).Split(',');
                if(parts.Length!=9||parts[0]!="BL1")return;
                var a=parts.Skip(1).Select(x=>long.TryParse(x,out long v)?v:-1).ToArray();
                if(a[0]<10000||a[0]>999000||a[1]<=0||a[1]>96000||a[2]<=0||a[2]>16*a[1]||a[2]%a[1]!=0||a[3]<0||a[4]<=a[3]||a[4]>10000000000){Range=null;return;}
                Range=new Position(a[0]/1000d,(double)a[3]/a[1],(double)(a[4]-a[3])/a[1],(int)(a[2]/a[1]),a[6]==1,DateTime.UtcNow);
            } finally{midiInAddBuffer(input,header,len);}
        });
    }
    public void Dispose(){
        epoch++;Range=null;
        if(!Opened)return;
        midiInReset(handle);
        if(prepared)midiInUnprepareHeader(handle,header,len);
        midiInClose(handle);handle=IntPtr.Zero;prepared=false;
        Marshal.FreeHGlobal(data);Marshal.FreeHGlobal(header);data=header=IntPtr.Zero;GC.KeepAlive(handler);
    }
}
