using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace Barline;
sealed partial class Toolbar {
    readonly TextBox tinyPrompt=Field();
    readonly TextBlock requestText=Label(""),reviewTitle=Head("Review"),chargeInfo=Label("",Muted,12);
    readonly CheckBox useTiming=Option("Use FL timing"),instrumental=Option("Instrumental");
    Button[] kinds;
    int selectedKind;
    bool canCheck,large,mirroring;
    double customWidth,customHeight;
    FrameworkElement reviewPanel,creditPanel,footer,miniAudio,miniMusic;
    Button checkNow,miniSend,mainPin,miniPin,sizeButton;
    string ticket;
    readonly string preference=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Barline","pinned");
    static CheckBox Option(string label)=>new(){Foreground=White,IsChecked=true,Content=label,Margin=new Thickness(5),VerticalAlignment=VerticalAlignment.Center};
    string Kind=>new[]{"loop","shot","song"}[selectedKind];
    bool Available=>tools.Any(t=>t["label"]?.ToString()==(selectedKind==2?"Create music":"Create loop / sound"));
    void RefreshTiming(){
        if(tempo!=null)Show(tempo,view==0||view==1&&ticket==null&&(advancedPanel?.Visibility==Visibility.Visible||useTiming.IsChecked==true&&createPanel?.Visibility==Visibility.Visible));
    }
    void ChooseKind(int i){
        selectedKind=i;useTiming.IsChecked=i==0;
        Show(instrumental,i==2);
        for(int k=0;k<kinds.Length;k++)Active(kinds[k],i==k);
        UpdateComposer();
    }
    void UpdateComposer(){
        if(draft==null)return;
        RefreshTiming();
        bool ready=!pending&&ticket==null&&!string.IsNullOrWhiteSpace(prompt.Text)&&Available;
        draft.IsEnabled=connected&&ready;
        draft.Content=connected&&!Available?"Unavailable":"Review & generate";
        Show(draft,connected);Show(signIn,!connected);
        Show(checkNow,canCheck&&ticket==null);checkNow.IsEnabled=!pending;
        if(miniSend!=null){
            miniSend.IsEnabled=!pending&&(!connected||ticket!=null||canCheck||ready);
            miniSend.Content=pending?"Working…":!connected?"Sign in":ticket!=null?"Review":canCheck?"Check":"Review";
        }
    }
    void Mirror(TextBox origin,TextBox dest){
        if(mirroring)return;
        mirroring=true;
        try{
            dest.Text=origin.Text;
            var c=origin.Text.FirstOrDefault(char.IsLetter);
            prompt.TextAlignment=tinyPrompt.TextAlignment=c>=0x0590&&c<=0x08FF?TextAlignment.Right:TextAlignment.Left;
        }finally{mirroring=false;}
        UpdateComposer();
    }
    UIElement ComposeUI(){
        signIn=Btn("Sign in with Suno",()=>{if(bridge==null)Connect();else Disconnect(true);},true);
        draft=Btn("Review & generate",Prepare,true);
        checkNow=Btn("Check status",Check);
        useTiming.Click+=(_,_)=>RefreshTiming();
        prompt.MinLines=3;prompt.ToolTip=tinyPrompt.ToolTip="Describe your sound";
        System.Windows.Automation.AutomationProperties.SetName(prompt,"Prompt");
        System.Windows.Automation.AutomationProperties.SetName(tinyPrompt,"Prompt");
        prompt.TextChanged+=(_,_)=>Mirror(prompt,tinyPrompt);
        tinyPrompt.TextChanged+=(_,_)=>Mirror(tinyPrompt,prompt);
        prompt.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Enter&&Keyboard.Modifiers==ModifierKeys.Control&&draft.IsEnabled){e.Handled=true;Prepare();}
        };
        kinds=new[]{Btn("Loop",()=>ChooseKind(0)),Btn("One-shot",()=>ChooseKind(1)),Btn("Song",()=>ChooseKind(2))};
        var types=Line(Row(kinds),instrumental);
        createPanel=V(types,Line(Label("Describe your sound",Muted,12),Quiet("Clear",()=>prompt.Clear())),prompt,Line(useTiming,signIn,draft));
        var scroll=Scroll(requestText);scroll.MaxHeight=182;
        reviewPanel=V(reviewTitle,Box(scroll,Tile,8),chargeInfo,Line(Btn("Generate",()=>Decide(true),true),Btn("Back to edit",()=>Decide(false))));
        ChooseKind(0);
        return V(Line(status,checkNow),loginPanel,sessionPanel,createPanel,libraryPanel,advancedPanel,reviewPanel,creditPanel);
    }
    void Prepare(){
        if(pending||!connected||!Available||ticket!=null||string.IsNullOrWhiteSpace(prompt.Text))return;
        bool follow=useTiming.IsChecked==true;
        var r=follow?JsonSerializer.SerializeToNode(Range()):new JsonObject();
        r["follow"]=follow;r["prompt"]=prompt.Text;r["kind"]=Kind;r["instrumental"]=instrumental.IsChecked==true;
        EndPreview();Send(new{cmd="compose",range=r});
    }
    void Decide(bool confirmed){
        if(ticket==null||!connected||pending)return;
        var key=ticket;ticket=null;requestText.Text="";SunoView();
        if(confirmed){
            canCheck=false;songs.Children.Clear();downloads.Children.Clear();output.Clear();
            Send(new{cmd="generate",ticket=key,confirmed=true});
            if(pending)status.Text="Generating in Suno…";
        }else Send(new{cmd="cancel-review",ticket=key});
    }
    void Check(){if(canCheck&&!pending&&connected&&ticket==null)Send(new{cmd="check"});}
    void SunoView(int index=0){
        bool review=ticket!=null&&connected;
        Show(loginPanel,!connected);Show(sessionPanel,connected&&!review);Show(creditPanel,connected&&!review);
        signIn.Content=bridge==null?"Sign in with Suno":"Cancel sign-in";
        Show(createPanel,!review&&(index==0||!connected));Show(libraryPanel,connected&&!review&&index==1);
        Show(advancedPanel,connected&&!review&&index==2);Show(reviewPanel,review);
        Active(createTab,index==0);Active(libraryTab,index==1);Active(advancedTab,index==2);
        if(index!=1)EndPreview();
        UpdateComposer();
        if(pages!=null)pages[1].ScrollToTop();
    }
    void QuickReview(){
        Compact(false);
        if(ticket!=null)return;
        if(!connected){if(bridge==null)Connect();return;}
        if(canCheck){Check();return;}
        SunoView();Prepare();
    }
    void SetPin(bool value,bool remember=true){
        Topmost=value;
        foreach(var b in new[]{mainPin,miniPin}){
            b.Foreground=value?Orange:Muted;
            b.ToolTip=value?"Unpin window":"Keep on top";
        }
        if(remember)try{
            Directory.CreateDirectory(Path.GetDirectoryName(preference));
            File.WriteAllText(preference,value?"1":"0");
        }catch(IOException){}catch(UnauthorizedAccessException){}
    }
    void FitDesktop(){
        var area=SystemParameters.WorkArea;
        if(area.Contains(new Point(Left,Top))){
            Left=Math.Max(area.Left,Math.Min(Left,area.Right-Width));
            Top=Math.Max(area.Top,Math.Min(Top,area.Bottom-Height));
        }
    }
    void Large(){
        if(compact)return;
        if(WindowState!=WindowState.Normal)WindowState=WindowState.Normal;
        large=!large;
        if(large){
            customWidth=Width;customHeight=Height;
            var area=SystemParameters.WorkArea;
            Width=Math.Min(Math.Max(Width,690),area.Width);Height=Math.Min(Math.Max(Height,760),area.Height);
        }else{Width=customWidth;Height=customHeight;}
        prompt.MinLines=large?5:3;
        sizeButton.ToolTip=large?"Restore window size":"Large window";
        sizeButton.Foreground=large?Orange:Muted;
        FitDesktop();
    }
    void Compact(bool on){
        if(on==compact)return;
        if(on&&WindowState!=WindowState.Normal)WindowState=WindowState.Normal;
        compact=on;
        if(on){
            normalHeight=Height;normalWidth=Width;
            if(view==2)Tab(0);
            MinHeight=100;Height=100;Width=483;ResizeMode=ResizeMode.CanMinimize;
        }else{ResizeMode=ResizeMode.CanResize;MinHeight=442;Height=normalHeight;Width=normalWidth;}
        Show(normal,!on);Show(small,on);FitDesktop();UpdateComposer();
    }
    void MakeStrip(){
        miniPin=IconButton("\uE718","Keep on top",()=>SetPin(!Topmost));
        miniAudio=Line(miniText,miniDrag,smallPrimary);
        miniSend=Btn("Review",QuickReview,true);
        miniMusic=Line(tinyPrompt,miniSend);
        var symbol=Brand(false);symbol.Cursor=Cursors.Hand;symbol.ToolTip="Switch Sync / Suno";
        symbol.MouseLeftButtonUp+=(_,_)=>Tab(view==1?0:1);
        var content=new Grid();content.Children.Add(miniAudio);content.Children.Add(miniMusic);
        var wrap=new DockPanel();DockPanel.SetDock(symbol,Dock.Left);wrap.Children.Add(symbol);
        wrap.Children.Add(Line(content,miniPin,IconButton("\uE740","Expand",()=>Compact(false))));small=wrap;
        bool pin=true;
        try{pin=!File.Exists(preference)||File.ReadAllText(preference)!="0";}catch(IOException){}catch(UnauthorizedAccessException){}
        SetPin(pin,false);UpdateComposer();
    }
}
