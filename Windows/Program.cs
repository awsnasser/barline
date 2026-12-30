using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;

namespace Barline;
sealed partial class Toolbar : Window {
    readonly static string Base=AppContext.BaseDirectory;
    readonly static string Returns=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyMusic),"Barline","Returns");
    readonly static Brush White=Paint("#F5F5F6"),Muted=Paint("#B1B3BA"),Orange=Paint("#FF813E"),Dark=Paint("#101113"),Tile=Paint("#232426"),Surface=Paint("#191A1C");
    static Brush Paint(string hex)=>(Brush)new BrushConverter().ConvertFromString(hex);
    static TextBlock Label(string str,Brush b=null,double size=13)=>new(){Text=str,Foreground=b??White,FontSize=size,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(3,4,3,4)};
    static TextBox Field(string val="",double w=0,int lines=1) {
        var t=new TextBox{Text=val,Background=Tile,Foreground=White,CaretBrush=Orange,BorderThickness=new Thickness(0),Padding=new Thickness(7,6,7,6),Margin=new Thickness(3),FontSize=14,AcceptsReturn=lines>1,TextWrapping=lines>1?TextWrapping.Wrap:TextWrapping.NoWrap,MinLines=lines,MaxLines=lines+3,VerticalScrollBarVisibility=lines>1?ScrollBarVisibility.Auto:ScrollBarVisibility.Hidden};
        if(w>0)t.Width=w;
        return t;
    }
    static Button Btn(string name,Action act,bool primary=false) {
        var b=new Button{Content=name,Foreground=primary?Dark:White,Background=primary?Orange:Tile,Padding=primary?new Thickness(13,9,13,9):new Thickness(10,6,10,6),BorderThickness=new Thickness(0),Margin=new Thickness(3),FontSize=13,FontWeight=FontWeights.SemiBold,Cursor=Cursors.Hand,VerticalAlignment=VerticalAlignment.Center};
        var frame=new FrameworkElementFactory(typeof(Border));
        frame.SetValue(Border.CornerRadiusProperty,new CornerRadius(8));
        frame.SetBinding(Border.BackgroundProperty,new System.Windows.Data.Binding("Background"){RelativeSource=System.Windows.Data.RelativeSource.TemplatedParent});
        frame.SetBinding(Border.PaddingProperty,new System.Windows.Data.Binding("Padding"){RelativeSource=System.Windows.Data.RelativeSource.TemplatedParent});
        var inner=new FrameworkElementFactory(typeof(ContentPresenter));
        inner.SetValue(HorizontalAlignmentProperty,HorizontalAlignment.Center);
        inner.SetValue(VerticalAlignmentProperty,VerticalAlignment.Center);
        frame.AppendChild(inner);
        b.Template=new ControlTemplate(typeof(Button)){VisualTree=frame};
        b.MouseEnter+=(_,_)=>b.Opacity=b.IsEnabled ? 0.82 : 0.55;
        b.MouseLeave+=(_,_)=>b.Opacity=b.IsEnabled?1:.55;
        b.IsEnabledChanged+=(_,_)=>b.Opacity=b.IsEnabled?1:.55;
        b.Click+=(_,_)=>{try{act();}catch(Exception e){MessageBox.Show(e.Message,"Barline");}};
        return b;
    }
    static Button Quiet(string name,Action act,string tooltip=null){
        var b=Btn(name,act);b.Foreground=Muted;b.Background=Brushes.Transparent;b.ToolTip=tooltip;b.Padding=new Thickness(6,5,6,5);return b;
    }
    static Button IconButton(string name,string tooltip,Action act){
        var b=Quiet(name,act,tooltip);b.FontFamily=new FontFamily("Segoe MDL2 Assets");b.FontSize=15;b.FontWeight=FontWeights.Normal;
        System.Windows.Automation.AutomationProperties.SetName(b,tooltip);return b;
    }
    static void Active(Button b,bool on){b.Background=on?Paint("#38393C"):Brushes.Transparent;b.Foreground=on?White:Muted;}
    static StackPanel V(params UIElement[] a){var p=new StackPanel();foreach(var i in a)p.Children.Add(i);return p;}
    static WrapPanel Row(params UIElement[] a){var p=new WrapPanel();foreach(var i in a)p.Children.Add(i);return p;}
    static DockPanel Line(UIElement main,params UIElement[] end){
        var p=new DockPanel();
        foreach(var c in end.Reverse()){DockPanel.SetDock(c,Dock.Right);p.Children.Add(c);}
        p.Children.Add(main);return p;
    }
    static Border Box(UIElement child,Brush fill,int inset=6)=>new(){Background=fill,Child=child,CornerRadius=new CornerRadius(10),Padding=new Thickness(inset),Margin=new Thickness(3,5,3,5)};
    static ScrollViewer Scroll(UIElement c)=>new(){Content=c,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
    static TextBlock Head(string s){var x=Label(s,White,15);x.FontWeight=FontWeights.SemiBold;x.Margin=new Thickness(3,11,3,4);return x;}
    static Expander Details(string title,UIElement body)=>new(){Header=title,Content=body,Foreground=White,Margin=new Thickness(3,8,3,8),HorizontalContentAlignment=HorizontalAlignment.Stretch};
    static void Show(UIElement c,bool on)=>c.Visibility=on?Visibility.Visible:Visibility.Collapsed;
    static void Open(string p)=>Process.Start(new ProcessStartInfo(p){UseShellExecute=true});
    static StackPanel Brand(bool full){
        var p=new StackPanel{Orientation=Orientation.Horizontal,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(3,0,6,0)};
        int k=0;foreach(int h in new[]{7,14,22,12,22,14,7})p.Children.Add(new Border{Height=h,Width=2.3,Background=k++==4?Orange:White,CornerRadius=new CornerRadius(1),Margin=new Thickness(1)});
        if(full){var word=Label("Barline",White,19);word.Margin=new Thickness(8,4,0,4);word.FontWeight=FontWeights.Bold;p.Children.Add(word);}
        return p;
    }
    readonly TextBox bpm=Field("128"),start=Field("1"),bars=Field("8"),meter=Field("4"),sourceIn=Field("0",86),sourceOut=Field("",86);
    readonly CheckBox pad=new(){Content="Pad from bar 1",Foreground=White,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(6)};
    readonly ComboBox mode=new(){ItemsSource=new[]{"Smart Sync","Trim / pad","Fit length","Fix drift"},SelectedIndex=0,Margin=new Thickness(3),Padding=new Thickness(6),MinWidth=110};
    readonly TextBlock note=Label("",Muted,12),wire=Label("",Muted,12),summary=Label("",White,14),duration=Label("",Muted,12),miniText=Label("",White,12);
    readonly StackPanel rows=V();
    readonly List<TextBox> labels=new();
    readonly MediaPlayer monitor=new();
    readonly MidiInput midi=new();
    readonly System.Windows.Controls.Primitives.UniformGrid wave=new(){Rows=1,Height=64};
    string[] files=Array.Empty<string>(),paths=Array.Empty<string>();
    JsonNode result;
    string folder,template,flExe;
    int side=0,revision=0,view=0,waveVersion;
    bool busy,compact;
    double normalHeight=553,normalWidth=484;
    FrameworkElement normal,small,tempo,empty,loaded,before,after,dragTile,handoff;
    ScrollViewer[] pages;
    Expander timing,inserts;
    Button syncTab,sunoTab,gear,primary,smallPrimary,miniDrag;
    [STAThread] public static void Main(){
        CultureInfo.CurrentCulture=CultureInfo.InvariantCulture;
        new Application().Run(new Toolbar());
    }
    Button DragButton(string text){
        var b=Btn(text,()=>{});b.ToolTip="Drag all rendered WAVs into the FL Playlist";b.Cursor=Cursors.SizeAll;
        b.PreviewMouseMove+=(_,e)=>{if(e.LeftButton==MouseButtonState.Pressed&&paths.Length>0&&!busy)DragDrop.DoDragDrop(b,new DataObject(DataFormats.FileDrop,paths),DragDropEffects.Copy);};
        return b;
    }
    void Tab(int index){
        Stop();EndPreview();view=index;
        for(int i=0;i<pages.Length;i++)Show(pages[i],index==i);
        Active(syncTab,index==0);Active(sunoTab,index==1);gear.Foreground=index==2?Orange:Muted;
        RefreshTiming();Show(footer,index!=1);Show(miniAudio,index!=1);Show(miniMusic,index==1);UpdateComposer();
    }
    void Primary(){
        if(busy)return;
        if(files.Length==0)ChooseFiles();
        else if(paths.Length==0)Run(Render);
        else Run(Project);
    }
    void RefreshUI(){
        bool selected=files.Length>0,ready=paths.Length>0;
        Show(empty,!selected);Show(loaded,selected);Show(before,!ready);Show(after,ready);Show(handoff,ready);Show(miniDrag,ready);
        Show(timing,selected&&(!ready||timing.IsExpanded));Show(dragTile,ready);Show(note,note.Text.Length>0);
        inserts.Header=files.Length==1?"1 mixer insert":files.Length+" mixer inserts";
        miniText.Text=bpm.Text+" BPM\n"+bars.Text+" bars · "+(selected?files.Length+(files.Length==1?" file":" files"):"No audio");
        string action=busy?"Working…":!selected?"Choose files":ready?"Send to FL":mode.SelectedIndex==0?"Sync & render":"Render";
        primary.Content=smallPrimary.Content=action;primary.IsEnabled=smallPrimary.IsEnabled=!busy;
        sourceIn.IsEnabled=sourceOut.IsEnabled=mode.SelectedIndex!=0;
        try{Range();duration.Text=(Number(meter)*Number(bars)*60/Number(bpm)).ToString("0.000")+" s";}
        catch{duration.Text="Check timing";}
    }
    void ResetFiles(){
        if(busy)return;
        waveVersion++;files=Array.Empty<string>();rows.Children.Clear();labels.Clear();wave.Children.Clear();
        folder=null;timing.IsExpanded=inserts.IsExpanded=false;mode.SelectedIndex=0;sourceIn.Text="0";sourceOut.Clear();pad.IsChecked=false;
        Dirty();
    }
    async void Waveform(string file){
        int ticket=++waveVersion;wave.Children.Clear();
        try{
            var r=await Media(new{cmd="wave",files=new[]{file},range=new{bpm=120,beats=4,meter=4,start=0}});
            if(ticket!=waveVersion)return;
            foreach(var h in r["peaks"].Deserialize<double[]>())wave.Children.Add(new Border{Width=1.6,Background=Muted,Height=1+h*61,VerticalAlignment=VerticalAlignment.Center,CornerRadius=new CornerRadius(1)});
        }catch(Exception e){if(ticket==waveVersion){note.Text=e.Message;Compact(false);RefreshUI();}}
    }
    Toolbar(){
        Title="Barline";Width=normalWidth;Height=normalHeight;MinWidth=462;MinHeight=442;Topmost=true;UseLayoutRounding=true;
        Background=Dark;Foreground=White;FontFamily=new FontFamily("Segoe UI");WindowStartupLocation=WindowStartupLocation.CenterScreen;
        mainPin=IconButton("\uE718","Keep on top",()=>SetPin(!Topmost));
        sizeButton=IconButton("\uE740","Large window",Large);
        syncTab=Btn("Sync",()=>Tab(0));sunoTab=Btn("Suno",()=>Tab(1));gear=IconButton("\uE713","Settings",()=>Tab(view==2?0:2));
        var top=Line(Brand(true),Box(Row(syncTab,sunoTab),Surface,0),gear,mainPin,sizeButton,IconButton("\uE73F","Compact mode",()=>Compact(true)));
        var grid=new System.Windows.Controls.Primitives.UniformGrid{Columns=4};
        void Slot(string name,TextBox field){
            field.Margin=new Thickness(3,0,3,0);field.Padding=new Thickness(4,0,0,2);field.FontSize=18;field.FontWeight=FontWeights.SemiBold;
            var caption=Label(name,Muted,11);caption.Margin=new Thickness(10,0,0,0);
            System.Windows.Automation.AutomationProperties.SetName(field,name);grid.Children.Add(V(caption,field));
        }
        Slot("BPM",bpm);Slot("Start bar",start);Slot("Bars",bars);Slot("Beats / bar",meter);meter.Foreground=Orange;
        tempo=V(Box(grid,Tile,7),Line(Row(Quiet("Use FL range",Adopt,"Capture the current Song selection"),wire),duration));
        empty=Box(V(Brand(false),Head("Drop audio here"),Label("WAV, MP3 or M4A · Up to 48 stems",Muted),Btn("Choose files",ChooseFiles,true)),Surface,22);
        foreach(FrameworkElement c in ((StackPanel)((Border)empty).Child).Children)c.HorizontalAlignment=HorizontalAlignment.Center;
        empty.Margin=new Thickness(3,16,3,8);
        summary.TextWrapping=TextWrapping.NoWrap;summary.TextTrimming=TextTrimming.CharacterEllipsis;summary.VerticalAlignment=VerticalAlignment.Center;
        var source=Line(summary,IconButton("\uE8B7","Replace audio",ChooseFiles),IconButton("\uE711","Clear audio",ResetFiles));
        before=Quiet("Analyse",()=>Run(Analyse));before.HorizontalAlignment=HorizontalAlignment.Left;
        timing=Details("Manual timing",V(Row(mode,pad),Row(V(Label("In (s)",Muted),sourceIn),V(Label("Out (s)",Muted),sourceOut),Btn("Reset",()=>{sourceIn.Text="0";sourceOut.Clear();})),Label("Smart Sync sets both points. Leave Out blank to use the full file.",Muted,12)));
        inserts=Details("Mixer inserts",rows);
        after=Line(Row(Btn("A  Original",()=>Compare(1)),Btn("B  Aligned",()=>Compare(2)),Quiet("Stop",Stop)),
            IconButton("\uE9E9","Edit timing",()=>{timing.IsExpanded=!timing.IsExpanded;RefreshUI();}),IconButton("\uE8B7","Show files",()=>{Ready();Open(folder);}));
        dragTile=DragButton("Drag stems");
        primary=Btn("Sync & render",Primary,true);
        handoff=Label("Drag into the current Playlist or send as a new project.",Muted,12);
        loaded=V(source,Box(wave,Brushes.Black,4),Line(timing,before),after,inserts,Line(primary,dragTile),handoff);
        note.Padding=new Thickness(3,3,3,6);
        var sync=Scroll(V(empty,loaded,note));
        var suno=Scroll(SunoUI());
        var setup=Scroll(V(Head("FL Studio"),Label("Read the tempo and selection from the Playlist.",Muted),
           Row(Btn("Show controller script",()=>Open(Base)),Btn("Connect MIDI return",ConnectMidi)),
           Details("MIDI setup",Label("Copy device_Barline.py to Settings\\Hardware\\Barline in your FL Studio user data folder. Refresh MIDI devices. Connect the Barline and Barline Return virtual MIDI ports with the same FL port number and select the Barline controller. Use Song mode and a constant tempo.",Muted)),
           Head("Files"),Btn("Show returns",()=>{Directory.CreateDirectory(Returns);Open(Returns);}),
           Details("Applications",V(Btn("Choose Empty.flp",()=>template=Select("Empty.flp","Empty.flp|Empty.flp")),Btn("Choose FL Studio executable",()=>flExe=Select("FL64.exe","FL Studio|FL64.exe;FL.exe")),Label("MP3 and M4A require FFmpeg on PATH.",Muted))),
           Details("Suno and privacy",Label("Local WAV sync works offline. Sign in only for Suno. Preparing a draft uses timing and your description. Review any cost before sending. Disconnect clears the panel. Files saved to disk stay there.",Muted)),Label("Barline   0.3.0",Muted,11)));
        pages=new[]{sync,suno,setup};
        var panel=new DockPanel{Margin=new Thickness(14,6,14,8)};
        var header=V(top,tempo);DockPanel.SetDock(header,Dock.Top);panel.Children.Add(header);
        footer=Row(Quiet("Show returns",()=>{Directory.CreateDirectory(Returns);Open(Returns);}),Quiet("Open Studio",()=>Open("https://suno.com/studio")));
        DockPanel.SetDock(footer,Dock.Bottom);panel.Children.Add(footer);
        var host=new Grid();foreach(var page in pages)host.Children.Add(page);panel.Children.Add(host);
        normal=panel;miniDrag=DragButton("Drag");smallPrimary=Btn("Choose files",Primary,true);
        miniText.VerticalAlignment=VerticalAlignment.Center;
        MakeStrip();
        small.Margin=new Thickness(10,0,10,0);small.VerticalAlignment=VerticalAlignment.Center;Show(small,false);
        var root=new Grid();root.Children.Add(normal);root.Children.Add(small);Content=root;Tab(0);RefreshUI();
        foreach(var t in new[]{bpm,start,bars,meter,sourceIn,sourceOut})t.TextChanged+=(_,_)=>Dirty();
        timing.Collapsed+=(_,_)=>RefreshUI();mode.SelectionChanged+=(_,_)=>Dirty();pad.Click+=(_,_)=>Dirty();
        AllowDrop=true;PreviewDragOver+=(_,e)=>{if(e.Data.GetDataPresent(DataFormats.FileDrop)){e.Effects=DragDropEffects.Copy;e.Handled=true;}};
        PreviewDrop+=(_,e)=>{if(e.Data.GetData(DataFormats.FileDrop) is string[] drop){e.Handled=true;LoadSet(drop);Tab(0);}};
        monitor.MediaFailed+=(_,_)=>{note.Text="Preview unavailable. Check local Windows media support.";RefreshUI();};
        monitor.MediaEnded+=(_,_)=>Stop();
        Closed+=(_,_)=>{Stop();Disconnect();midi.Dispose();};
        var baseDir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"Image-Line");
        if(Directory.Exists(baseDir))foreach(string d in Directory.GetDirectories(baseDir,"FL Studio*").OrderByDescending(s=>s)){
            var blank=Path.Combine(d,"Data","Templates","Empty","Empty.flp");
            if(File.Exists(blank)&&File.Exists(Path.Combine(d,"FL64.exe"))){template=blank;flExe=Path.Combine(d,"FL64.exe");break;}
        }
    }
    void ConnectMidi(){
        midi.Connect();wire.Text="Listening on Barline Return";
    }
    void Adopt(){
        if(!midi.Opened){ConnectMidi();wire.Text="Listening. Select a range and press again.";return;}
        var info=midi.Range;
        if(info==null||DateTime.UtcNow-info.Arrived>TimeSpan.FromSeconds(5)||!info.Song)throw new Exception("Select a Song range in FL. Check the MIDI return in Setup.");
        bpm.Text=info.Bpm.ToString("0.######");meter.Text=info.Meter.ToString();start.Text=(1+info.Start/info.Meter).ToString("0.######");bars.Text=(info.Beats/info.Meter).ToString("0.######");wire.Text="FL range captured";
    }
    string Select(string file,string filter){
        var d=new OpenFileDialog{Title="Choose "+file,Filter=filter};
        if(d.ShowDialog(this)!=true)throw new Exception("Selection cancelled.");
        return d.FileName;
    }
    void ChooseFiles(){
        var dialog=new OpenFileDialog{Multiselect=true,Filter="Audio|*.wav;*.wave;*.mp3;*.m4a"};
        if(!busy && dialog.ShowDialog(this)==true)LoadSet(dialog.FileNames);
    }
    void LoadSet(string[] items){
        if(busy){note.Text="Finish processing the current set first.";RefreshUI();return;}
        if(items.Length<1||items.Length>48||items.Any(f=>!File.Exists(f)||!new[]{".wav",".wave",".m4a",".mp3"}.Contains(Path.GetExtension(f).ToLowerInvariant()))){note.Text="Choose 1 to 48 supported audio files.";Compact(false);RefreshUI();return;}
        Dirty();files=items;rows.Children.Clear();labels.Clear();sourceIn.Text="0";sourceOut.Clear();mode.SelectedIndex=0;timing.IsExpanded=false;
        summary.Text=Path.GetFileName(items[0]);Waveform(items[0]);
        for(int i=0;i<items.Length;i++){
            int index=i;
            var name=Field(Path.GetFileNameWithoutExtension(items[i]),195);name.MaxLength=90;name.ToolTip=Path.GetFileName(items[i]);labels.Add(name);
            rows.Children.Add(Row(Label((i+1).ToString("00"),Orange,15),name,Btn(i==0?"Reference":"Use first",()=>{
                if(index==0||busy)return;
                var names=Names();(names[0],names[index])=(names[index],names[0]);
                var arr=(string[])files.Clone();(arr[0],arr[index])=(arr[index],arr[0]);LoadSet(arr);
                for(int k=0;k<arr.Length;k++)labels[k].Text=names[k];
            })));
        }
        note.Text="";RefreshUI();
    }
    void Dirty(){revision++;Stop();paths=Array.Empty<string>();result=null;note.Text="";RefreshUI();}
    string[] Names()=>labels.Select((t,i)=>string.IsNullOrWhiteSpace(t.Text)?"Stem "+(i+1):t.Text.Trim()[..Math.Min(95,t.Text.Trim().Length)]).ToArray();
    double Number(TextBox t){if(!double.TryParse(t.Text.Replace(',','.'),NumberStyles.Float,CultureInfo.InvariantCulture,out double d)||!double.IsFinite(d))throw new Exception("Enter a valid number.");return d;}
    object Range(){
        double b=Number(bpm),m=Number(meter),s=Number(start),n=Number(bars);
        if(b<10||b>999||m!=Math.Truncate(m)||m<1||m>16||s<1||n<=0||n*m*60/b>900)throw new Exception("Check the tempo and selection. Maximum duration is 15 minutes.");
        return new{bpm=b,beats=n*m,meter=(int)m,start=(s-1)*m};
    }
    static Process Node(string script){
        var si=new ProcessStartInfo("node"){WorkingDirectory=Base,UseShellExecute=false,RedirectStandardInput=true,RedirectStandardOutput=true,StandardInputEncoding=new UTF8Encoding(false),StandardOutputEncoding=Encoding.UTF8,CreateNoWindow=true};
        si.ArgumentList.Add(Path.Combine(Base,script));
        return Process.Start(si)??throw new Exception("Install Node.js 22 or later.");
    }
    static async Task<JsonNode> Media(object req){
        using var child=Node("media.cjs");
        await child.StandardInput.WriteAsync(JsonSerializer.Serialize(req));child.StandardInput.Close();
        var response=await child.StandardOutput.ReadToEndAsync();await child.WaitForExitAsync();
        var obj=JsonNode.Parse(response);
        if(obj?["error"]!=null)throw new Exception(obj["error"].ToString());
        return obj??throw new Exception("No response from audio engine.");
    }
    async void Run(Func<Task> operation){
        if(busy)return;Stop();busy=true;RefreshUI();
        try{await operation();}catch(Exception e){note.Text=e.Message;Compact(false);if(files.Length>0&&paths.Length==0)timing.IsExpanded=true;}finally{busy=false;RefreshUI();if(note.Text.Length>0)note.BringIntoView();}
    }
    async Task Analyse(){
        int v=revision;note.Text="Listening for transients…";RefreshUI();
        var e=await Media(new{cmd="analyse",files,range=Range()});
        if(v!=revision)return;
        note.Text=$"{e["tempo"]} BPM    /    {e["bars"]} bars    /    {e["confidence"]}% confidence    /    {e["start"]} s in\n{e["detail"]}";
    }
    async Task Render(){
        Dirty();int v=revision;note.Text="Processing all stems with a shared timing map…";RefreshUI();
        var r=await Media(new{cmd="render",files,range=Range(),names=Names(),root=Returns,pad=pad.IsChecked==true,sourceIn=Number(sourceIn),sourceOut=sourceOut.Text.Trim()==""?0:Number(sourceOut),mode=new[]{"smart","trim","fit","drift"}[mode.SelectedIndex]});
        if(v!=revision)return;
        result=r;paths=r["paths"].Deserialize<string[]>();folder=r["folder"].ToString();
        note.Text="";timing.IsExpanded=inserts.IsExpanded=false;
    }
    void Ready(){if(paths.Length==0||result==null)throw new Exception("Render your stems first.");}
    void Stop(){monitor.Close();side=0;}
    void Compare(int value){
        Ready();EndPreview();if(side==value){Stop();return;}
        var map=result["marks"].Deserialize<double[][]>();double rate=(double)result["rate"],leading=(double)result["pad"];
        double sample=side==0?map[0][value==1?1:0]:monitor.Position.TotalSeconds*rate-(side==2?leading:0);
        if(side!=0){
            int x=side==1?1:0,y=1-x;
            int k=1;while(k<map.Length-1&&map[k][x]<=sample)k++;
            var a=map[k-1];var b=map[k];double p=Math.Clamp((sample-a[x])/(b[x]-a[x]),0,1);
            sample=a[y]+p*(b[y]-a[y]);
        }
        Stop();side=value;monitor.Open(new Uri(value==1?result["input"].ToString():paths[0]));
        monitor.Position=TimeSpan.FromSeconds((sample+(value==2?leading:0))/rate);monitor.Play();
    }
    async Task Project(){
        Ready();int v=revision;
        if(!File.Exists(template))template=Select("Empty.flp","Empty.flp|Empty.flp");
        if(!Path.GetFileName(template).Equals("Empty.flp",StringComparison.OrdinalIgnoreCase))throw new Exception("Use the stock Empty.flp template.");
        note.Text="Packaging audio and mixer routes…";RefreshUI();
        var batch=paths;var root=folder;
        var r=await Media(new{cmd="project",paths=batch,names=Names(),range=Range(),template,pad=pad.IsChecked==true});
        string flp=r["flp"].ToString(),zip=Path.ChangeExtension(flp,".zip");
        await Task.Run(()=>{using var archive=ZipFile.Open(zip,ZipArchiveMode.Create);archive.CreateEntryFromFile(flp,"Barline.flp");foreach(var p in batch)archive.CreateEntryFromFile(p,Path.GetFileName(p),CompressionLevel.Fastest);});
        if(v!=revision)return;
        note.Text="FL package ready. "+Path.GetFileName(zip);
        if(MessageBox.Show(this,"Open this new project in FL Studio? Save any current work in FL first. Choose No to show the folder.","Send to FL",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)!=MessageBoxResult.Yes){Open(root);return;}
        if(!File.Exists(flExe))flExe=Select("FL64.exe","FL Studio|FL64.exe;FL.exe");
        if(!new[]{"fl64.exe","fl.exe"}.Contains(Path.GetFileName(flExe).ToLowerInvariant()))throw new Exception("Select the FL Studio application.");
        var si=new ProcessStartInfo(flExe){UseShellExecute=false};si.ArgumentList.Add(zip);Process.Start(si);
    }
}
