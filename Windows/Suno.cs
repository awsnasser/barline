using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
namespace Barline;
sealed partial class Toolbar {
    readonly TextBlock status=Label("Write here first. Sign in to generate with Suno credits.",Muted),balance=Label("Credits   –     Downloads   –",White,15),cost=Label("Check your plan before sending.",Muted),hint=Label("",Muted);
    readonly TextBox query=Field("",235),prompt=Field("",0,2),args=Field("{}",0,4),output=Field("",0,4);
    readonly StackPanel songs=V(),downloads=V();
    readonly ComboBox actions=new(){Padding=new Thickness(8),Margin=new Thickness(3)};
    readonly MediaPlayer audition=new();
    readonly static JsonSerializerOptions pretty=new(){WriteIndented=true};
    JsonArray tools=new(); Process bridge;
    bool pending,connected;
    int generation;
    string previewFile;
    JsonNode Tool=>actions.SelectedIndex>=0&&actions.SelectedIndex<tools.Count?tools[actions.SelectedIndex]:null;
    FrameworkElement loginPanel,sessionPanel,createPanel,libraryPanel,advancedPanel;
    Button createTab,libraryTab,advancedTab,signIn,draft;
    Expander editRequest,showReply,prices;
    UIElement SunoUI(){
        output.IsReadOnly=true;output.IsUndoEnabled=false;
        actions.SelectionChanged+=(_,_)=>{downloads.Children.Clear();args.Text="{}";hint.Text=Tool?["help"]?.ToString()??"";};
        audition.MediaFailed+=(_,_)=>status.Text="Preview unavailable. Open the song in Suno.";
        audition.MediaEnded+=(_,_)=>EndPreview();
        loginPanel=Head("Create with Suno");
        createTab=Btn("Create",()=>SunoView(0));libraryTab=Btn("Library",()=>SunoView(1));
        advancedTab=IconButton("\uE9E9","Advanced actions",()=>SunoView(2));
        var tabs=Line(Row(createTab,libraryTab),advancedTab,IconButton("\uE7E8","Disconnect Suno",()=>Disconnect()));
        query.ToolTip="Search your library";query.Width=double.NaN;
        query.KeyDown+=(_,e)=>{if(e.Key==System.Windows.Input.Key.Enter){e.Handled=true;Send(new{cmd="library",query=query.Text});}};
        libraryPanel=V(Line(query,Btn("Load",()=>Send(new{cmd="library",query=query.Text})),Quiet("Stop",EndPreview)),songs);
        editRequest=Details("Edit JSON",args);showReply=Details("Response",output);
        advancedPanel=V(actions,hint,editRequest,Details("Input schema",schema),Btn("Review & send",Review,true),showReply);
        prices=Details("Rates",cost);
        sessionPanel=V(tabs,downloads);
        creditPanel=V(Line(balance,IconButton("\uE72C","Refresh credits and rates",()=>Send(new{cmd="overview"}))),prices);
        var body=ComposeUI();SunoView();
        return body;
    }
    readonly TextBlock schema=Label("",Muted);
    async void Connect(){
        if(connected||pending)return;
        Disconnect(true);
        int stamp=generation;
        try{
            var proc=bridge=Node("suno.cjs");
            actions.SelectionChanged+=RefreshSchema;SunoView();
            Send(new{cmd="connect"},true);
            while(proc==bridge&&await proc.StandardOutput.ReadLineAsync() is string line){
                if(stamp!=generation)return;
                Receive(JsonNode.Parse(line));UpdateComposer();
            }
            if(stamp==generation){Disconnect(!connected);status.Text="Session ended. Reconnect when ready.";}
        }catch(Exception e){if(stamp!=generation)return;if(bridge!=null){Disconnect(!connected);status.Text=e.Message;}else if(!connected)status.Text="Install Node.js 22 or later and reconnect.";}
    }
    void RefreshSchema(object sender,SelectionChangedEventArgs e)=>schema.Text=Tool?["schema"]?.ToString()??"";
    void Disconnect(bool keepDraft=false){
        canCheck=false;ticket=null;requestText.Text="";chargeInfo.Text="";
        generation++;EndPreview();pending=false;connected=false;
        var p=bridge;bridge=null;
        if(p!=null){try{p.StandardInput.Close();if(!p.HasExited)p.Kill(true);}catch{}p.Dispose();}
        actions.Items.Clear();actions.SelectionChanged-=RefreshSchema;tools=new();
        songs.Children.Clear();downloads.Children.Clear();output.Clear();schema.Text="";
        foreach(var field in new[]{query,args}){field.IsUndoEnabled=false;field.Text=field==args?"{}":"";field.IsUndoEnabled=true;}
        if(!keepDraft){
            prompt.IsUndoEnabled=tinyPrompt.IsUndoEnabled=false;prompt.Clear();tinyPrompt.Clear();
            prompt.IsUndoEnabled=tinyPrompt.IsUndoEnabled=true;ChooseKind(0);instrumental.IsChecked=true;
        }
        status.Text="Disconnected";balance.Text="Credits   –     Downloads   –";cost.Text="Refresh for current rates.";hint.Text="";editRequest.IsExpanded=showReply.IsExpanded=prices.IsExpanded=false;SunoView();
    }
    void Send(object req,bool login=false){
        if(bridge==null||(!connected&&!login)){status.Text="Connect Suno first.";return;}
        if(pending){status.Text="Wait for the current request.";return;}
        pending=true;UpdateComposer();status.Text="Working…";
        try{bridge.StandardInput.WriteLine(JsonSerializer.Serialize(req));bridge.StandardInput.Flush();}
        catch{Disconnect();status.Text="Session unavailable. Connect again.";}
    }
    void Review(){
        if(pending||Tool==null){status.Text="Connect and choose an action.";return;}
        var payload=JsonNode.Parse(args.Text)?.AsObject()??throw new Exception("Enter a JSON object.");
        string label=Tool["label"].ToString(),name=Tool["name"].ToString();
        bool charge=label=="Download audio"&&payload["confirm"]?.ToString().ToLowerInvariant()=="true";
        string warning=charge?"This authorises a download credit. Check the clip ID and format.":"Your Suno plan may charge credits. One request may produce multiple sounds.";
        string detail=payload.ToJsonString(pretty);
        var dialog=new Window{Owner=this,Title=label,Width=430,Height=525,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=Dark,ResizeMode=ResizeMode.CanResize,Topmost=Topmost};
        var body=Field(detail,0,7);body.IsReadOnly=true;body.MaxHeight=210;
        var cancel=Btn("Cancel",()=>dialog.DialogResult=false);cancel.IsCancel=true;cancel.IsDefault=true;
        dialog.Content=Scroll(V(Head(label),Label(warning),Label(balance.Text,Muted),Label(cost.Text,Muted),body,Row(cancel,Btn(charge?"Authorise download":"Send request",()=>dialog.DialogResult=true,true))));
        if(dialog.ShowDialog()!=true)return;
        if(charge){var copy=payload.DeepClone();copy["confirm"]=false;args.Text=copy.ToJsonString(pretty);}
        Send(new{cmd="call",name,args=payload,confirmed=true});
    }
    void GetAudio(string id){
        int index=tools.ToList().FindIndex(t=>t["label"].ToString()=="Download audio");
        if(index<0)throw new Exception("Downloads are unavailable for this account.");
        actions.SelectedIndex=index;
        var obj=new JsonObject();
        foreach(var f in Tool["fields"].AsArray()){
            string key=f["key"].ToString(),norm=key.Replace("_","").ToLowerInvariant();
            if(Regex.IsMatch(norm,"^(clipid|audioid|songid|id|clipids|audioids|songids)$"))obj[key]=f["kind"].ToString()=="array"?new JsonArray(JsonValue.Create(id)):JsonValue.Create(id);
            if(f["options"].AsArray().FirstOrDefault(v=>v.ToString().Equals("wav",StringComparison.OrdinalIgnoreCase)) is JsonNode wav)obj[key]=wav.ToString();
        }
        downloads.Children.Clear();args.Text=obj.ToJsonString(pretty);status.Text="Review the format and clip before downloading.";SunoView(2);editRequest.IsExpanded=false;showReply.IsExpanded=false;
    }
    static Uri Safe(string raw,bool media){
        if(!Uri.TryCreate(raw,UriKind.Absolute,out var u)||u.Scheme!="https"||!u.IsDefaultPort||u.UserInfo!="")throw new Exception("Unexpected Suno address.");
        var h=u.IdnHost.ToLowerInvariant();
        if(h=="suno.com"||h.EndsWith(".suno.com")||h=="suno.ai"||h.EndsWith(".suno.ai"))return u;
        if(media&&h=="suno-data-uploads.s3.amazonaws.com"&&Regex.IsMatch(u.AbsolutePath,@"^/studio/uploads/[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}\.(wav|mp3|m4a)$",RegexOptions.IgnoreCase))return u;
        throw new Exception("Unexpected audio link.");
    }
    void Receive(JsonNode a){
        pending=false;
        string action=a["action"]?.ToString()??"";
        string key=a["event"].ToString();
        if(key=="login"){pending=true;Open(Safe(a["url"].ToString(),false).AbsoluteUri);status.Text="Finish sign-in in your browser.";return;}
        if(key=="connected"){
            connected=true;tools=a["tools"].AsArray();
            foreach(var t in tools)actions.Items.Add(t["label"].ToString());
            if(tools.Count>0)actions.SelectedIndex=0;
            status.Text="Connected · Session only";SunoView();return;
        }
        if(key=="error"){if(!connected)Disconnect(true);status.Text=a["message"]?.ToString();return;}
        if(key=="cancelled"){status.Text="";return;}
        if(key=="review"){
            ticket=a["ticket"]?.ToString();requestText.Text=a["review"]?.ToString()??"";
            if(string.IsNullOrEmpty(ticket)||string.IsNullOrEmpty(requestText.Text)){ticket=null;status.Text="Review unavailable. Try again.";return;}
            reviewTitle.Text="Review "+(a["kind"]?.ToString()=="shot"?"one-shot":a["kind"]?.ToString());
            chargeInfo.Text=balance.Text+"\nSuno may charge credits for multiple results. Cost varies.";
            status.Text="";SunoView();return;
        }
        bool generated=a["generated"]?.GetValue<bool>()==true;
        if(generated){canCheck=a["canCheck"]?.GetValue<bool>()==true;songs.Children.Clear();SunoView();}
        if(key=="draft"){
            actions.SelectedIndex=tools.ToList().FindIndex(t=>t["name"].ToString()==action);
            downloads.Children.Clear();args.Text=a["output"].ToString();status.Text="Review the prepared request before sending.";SunoView(2);editRequest.IsExpanded=false;showReply.IsExpanded=false;return;
        }
        output.Text=a["output"]?.ToString()??"";
        if(key=="overview"||a["stats"]?["balance"]!=null||a["stats"]?["downloads"]!=null){
            var stats=a["stats"];
            balance.Text="Credits    "+(stats?["balance"]?.ToString()??"—")+"       Downloads    "+(stats?["downloads"]?.ToString()??"—");
            if(key=="overview"){
                var rates=a["prices"]?.AsArray().OrderByDescending(x=>x["label"].ToString().Contains("sound")).Take(4).Select(t=>t["label"]+"   "+t["amount"]).ToArray();
                cost.Text=rates?.Length>0?string.Join("\n",rates):"Cost unavailable. Check current rates in Suno.";
                status.Text="Credits updated";return;
            }
        }
        status.Text=a["failed"]?.ToString().ToLowerInvariant()=="true"?"Request rejected. Check the response.":"Response received.";
        if(action.EndsWith("-create")||action=="audio-midi"||action=="audio-download"&&a["stats"]?["downloads"]==null)balance.Text="Refresh for your current balance.";
        if(a["tracks"] is JsonArray tracks&&(tracks.Count>0||action.StartsWith("library-"))){
            SunoView(1);EndPreview();songs.Children.Clear();
            foreach(var t in tracks.Take(24)){
                var row=Row();
                if(t["stream"]!=null)row.Children.Add(Btn("Listen",()=>Fetch(t["stream"].ToString(),true)));
                if(t["page"]!=null)row.Children.Add(Btn("Open",()=>Open(Safe(t["page"].ToString(),false).AbsoluteUri)));
                if(t["id"]!=null)row.Children.Add(Btn("Get audio",()=>GetAudio(t["id"].ToString())));
                songs.Children.Add(V(Label(t["title"]+"    /    "+t["status"]),row));
            }
            if(tracks.Count==0)songs.Children.Add(Label("No tracks found.",Muted));
        }
        if(generated){
            if(a["failed"]?.GetValue<bool>()==true){SunoView(2);status.Text="Request declined. Check Response.";}
            else if(canCheck)status.Text="Processing in Suno.";
            else status.Text=songs.Children.Count==0?"Request received. Refresh Library for results.":"Results ready";
        }
        downloads.Children.Clear();
        if(action=="audio-download"&&a["failed"]?.ToString().ToLowerInvariant()!="true"){
            SunoView(2);
            if(a["stats"]?["requiresCredit"]?.ToString().ToLowerInvariant()=="true"){
                status.Text="Download credit required. Review and authorise separately.";
                downloads.Children.Add(Btn("Review download credit",()=>{
                   if(Tool?["label"].ToString()!="Download audio")throw new Exception("Select Download audio.");
                   var obj=JsonNode.Parse(args.Text);obj["confirm"]=true;args.Text=obj.ToJsonString(pretty);
                   try{Review();}finally{obj["confirm"]=false;args.Text=obj.ToJsonString(pretty);}
                }));
            }else foreach(var link in a["links"]?.AsArray()??new JsonArray()){
                string url=link.ToString();var u=Safe(url,true);
                if(Regex.IsMatch(u.AbsolutePath,@"\.(wav|m4a|mp3)$",RegexOptions.IgnoreCase))
                    downloads.Children.Add(Btn("Import "+Path.GetExtension(u.AbsolutePath).ToUpperInvariant()+" into Sync",()=>Fetch(url,false),true));
            }
        }
    }
    int playToken;
    void EndPreview(){playToken++;audition.Close();if(previewFile!=null)try{File.Delete(previewFile);}catch{}previewFile=null;}
    async void Fetch(string url,bool preview){
        EndPreview();int play=playToken;int stamp=generation;
        string dest=null;
        try{
            var u=Safe(url,true);status.Text="Receiving audio…";
            using var http=new HttpClient(new HttpClientHandler{AllowAutoRedirect=false}){Timeout=TimeSpan.FromMinutes(3)};
            for(int i=0;i<5;i++){
                using var r=await http.GetAsync(u,HttpCompletionOption.ResponseHeadersRead);
                if((int)r.StatusCode>=300&&(int)r.StatusCode<400&&r.Headers.Location!=null){u=Safe(new Uri(u,r.Headers.Location).AbsoluteUri,true);continue;}
                r.EnsureSuccessStatusCode();
                var ext=Path.GetExtension(u.AbsolutePath).ToLowerInvariant();
                if(!new[]{".wav",".mp3",".m4a"}.Contains(ext))ext=r.Content.Headers.ContentType?.MediaType switch{"audio/wav" or "audio/x-wav"=>".wav","audio/mpeg"=>".mp3","audio/mp4"=>".m4a",_=>throw new Exception()};
                var root=preview?Path.GetTempPath():Returns;
                Directory.CreateDirectory(root);dest=Path.Combine(root,"Suno-"+Guid.NewGuid().ToString("N")+ext);
                await using(var src=await r.Content.ReadAsStreamAsync())
                await using(var file=File.Open(dest,FileMode.CreateNew,FileAccess.Write)){
                    byte[] chunk=new byte[65536];int n;
                    while((n=await src.ReadAsync(chunk))>0){
                        if(file.Position+n>(preview?64000000:520000000)||stamp!=generation||preview&&play!=playToken)throw new Exception();
                        await file.WriteAsync(chunk.AsMemory(0,n));
                    }
                    if(file.Position<44)throw new Exception();
                }
                if(stamp!=generation||preview&&play!=playToken)return;
                var head=new byte[12];
                await using(var check=File.OpenRead(dest)){await check.ReadExactlyAsync(head);}
                bool ok=ext switch{
                    ".wav"=>head.AsSpan(0,4).SequenceEqual("RIFF"u8)&&head.AsSpan(8,4).SequenceEqual("WAVE"u8),
                    ".mp3"=>head.AsSpan(0,3).SequenceEqual("ID3"u8)||head[0]==255&&(head[1]&224)==224,
                    ".m4a"=>head.AsSpan(4,4).SequenceEqual("ftyp"u8),
                    _=>false
                };
                if(!ok||stamp!=generation||preview&&play!=playToken)throw new Exception();
                if(preview){previewFile=dest;audition.Open(new Uri(dest));audition.Play();status.Text="Playing preview.";}
                else if(busy){status.Text="Saved in Returns. Open the file after the render finishes."; }
                else{LoadSet(new[]{dest});status.Text="Imported into Sync.";Tab(0);}
                dest=null;return;
            }
            throw new Exception();
        }catch{if(stamp==generation&&(!preview||play==playToken))status.Text="Could not load this audio. Refresh the library or export from Studio.";}
        finally{if(dest!=null)try{File.Delete(dest);}catch{}}
    }
}
