using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace RelicDesktop {
 public static class Entry {
    public static int Run(string app,string root,string[] args) {
        Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
        using(var form=new DeskForm(app,root,args)){Application.Run(form);return form.ExitCode;}
    }
 }
 internal sealed class DeskForm:Form {
    delegate bool EnumWindowProc(IntPtr h,IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowProc callback,IntPtr p);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h,int cmd);
    readonly int validationMarks;
    readonly string app,root,report,screenshot;readonly bool testing;
    WebView2 view;Label loading;Process server;string origin;bool closing,closed,starting,recoveringServer;public int ExitCode=0;
    static string Value(string[] args,string key){int i=Array.IndexOf(args,key);return i>=0&&i+1<args.Length?args[i+1]:null;}
    protected override bool ShowWithoutActivation { get { return testing; } }
    protected override CreateParams CreateParams { get { var value=base.CreateParams;if(testing)value.ExStyle|=0x08000000;return value; } }
    public DeskForm(string appPath,string rootPath,string[] args){
        app=appPath;root=rootPath;testing=args.Contains("--self-test");report=Value(args,"--report");screenshot=Value(args,"--screenshot");
        int.TryParse(Value(args,"--validation-marks"),out validationMarks);
        Text="绷铁遗器一键分解 · v1.7.5";StartPosition=FormStartPosition.CenterScreen;AutoScaleMode=AutoScaleMode.None;BackColor=Color.White;
        // WinForms dimensions are physical pixels; WebView2 uses device-independent pixels.
        float scale;using(var graphics=CreateGraphics())scale=graphics.DpiX/96f;
        var area=Screen.FromControl(this).WorkingArea;
        ClientSize=new Size(Math.Min((int)(1000*scale),area.Width-60),Math.Min((int)(740*scale),area.Height-95));
        MinimumSize=new Size(Math.Min((int)(780*scale),area.Width-60),Math.Min((int)(620*scale),area.Height-60));
        string icon=Path.Combine(app,"app.ico");if(File.Exists(icon))Icon=new Icon(icon);
        loading=new Label{Dock=DockStyle.Fill,Text="正在启动遗器整理助手…",TextAlign=ContentAlignment.MiddleCenter,Font=new Font("Microsoft YaHei UI",13)};Controls.Add(loading);
        if(testing){ShowInTaskbar=false;Location=new Point(-10000,-10000);StartPosition=FormStartPosition.Manual;}
        Trace("Constructed desktop form");
        Shown+=async(s,e)=>await Start();FormClosing+=OnClosing;
    }
    async Task Start(){
        starting=true;
        bool launchedServer=false;
        try {
            Trace("Starting desktop services");
            string version;
            try { version=CoreWebView2Environment.GetAvailableBrowserVersionString(); }
            catch(WebView2RuntimeNotFoundException) {
                if(testing)throw;
                loading.Text="需要安装 Microsoft Edge WebView2 Runtime。\n安装后重新打开本工具。";
                var button=new Button{Text="打开微软官方下载页",AutoSize=true,Anchor=AnchorStyles.None,Location=new Point(510,470)};
                button.Click+=(s,e)=>OpenExternal("https://developer.microsoft.com/microsoft-edge/webview2/");Controls.Add(button);button.BringToFront();return;
            }
            Trace("Found WebView2 "+version);
            Directory.CreateDirectory(Path.Combine(root,"data"));
            launchedServer=true;
            await StartLocalServer();
            if(closing)return;
            await CreateView();
            if(closing)return;
            await NavigateToApp();
            if(testing){
                var selfTest=SelfTest(version);
                if(await Task.WhenAny(selfTest,Task.Delay(30000))!=selfTest&&!closed&&!closing)
                    throw new TimeoutException("Desktop verification exceeded 30 seconds.");
            }
        }catch(Exception e){if(testing)Fail(e);else RecoverLocalServer();}
        finally{
            starting=false;
            if(launchedServer&&!testing&&!closing&&(server==null||server.HasExited))RecoverLocalServer();
        }
    }
    async Task CreateView(){
            if(view!=null){Controls.Remove(view);view.Dispose();}
            view=new WebView2{Dock=DockStyle.Fill};
            Controls.Add(view);view.BringToFront();
            var options=new CoreWebView2EnvironmentOptions("--no-proxy-server");
            var envTask=CoreWebView2Environment.CreateAsync(null,Path.Combine(root,"webview"),options);
            if(await Task.WhenAny(envTask,Task.Delay(20000))!=envTask)throw new TimeoutException("WebView2 环境准备超时。");
            var env=await envTask;
            // All app pages are served by our session-authenticated loopback service.
            var initialize=view.EnsureCoreWebView2Async(env);
            if(await Task.WhenAny(initialize,Task.Delay(20000))!=initialize)throw new TimeoutException("WebView2 启动超时。");
            await initialize;
            Trace("Created embedded WebView2");
            view.CoreWebView2.Settings.AreDevToolsEnabled=false;Trace("Disabled devtools");
            view.CoreWebView2.Settings.AreDefaultContextMenusEnabled=false;Trace("Configured context menu");
            view.CoreWebView2.Settings.IsStatusBarEnabled=false;Trace("Configured status bar");
            view.CoreWebView2.ProcessFailed+=(s,e)=>{
                if(testing||closing||starting||recoveringServer)return;
                if(e.ProcessFailedKind==CoreWebView2ProcessFailedKind.RenderProcessExited||
                   e.ProcessFailedKind==CoreWebView2ProcessFailedKind.RenderProcessUnresponsive||
                   e.ProcessFailedKind==CoreWebView2ProcessFailedKind.BrowserProcessExited)
                    BeginInvoke(new Action(RecoverLocalServer));
            };
            view.CoreWebView2.PermissionRequested+=(s,e)=>e.State=CoreWebView2PermissionState.Deny;
            view.CoreWebView2.WebMessageReceived+=(s,e)=>{if(!testing&&e.Source.StartsWith(origin+"/",StringComparison.Ordinal)&&e.TryGetWebMessageAsString()=="focus-game")FocusGame();};
            view.CoreWebView2.NavigationStarting+=(s,e)=>{
                Trace("Navigation started");
                Uri u; if(!Uri.TryCreate(e.Uri,UriKind.Absolute,out u)||u.GetLeftPart(UriPartial.Authority)!=origin){e.Cancel=true;if(Uri.TryCreate(e.Uri,UriKind.Absolute,out u)&&u.Scheme=="https")OpenExternal(e.Uri);}
            };
            if(testing){
                view.CoreWebView2.ContentLoading+=(s,e)=>Trace("WebView2 content loading");
                view.CoreWebView2.DOMContentLoaded+=(s,e)=>Trace("WebView2 document loaded");
            }
            view.CoreWebView2.NewWindowRequested+=(s,e)=>{e.Handled=true;OpenExternal(e.Uri);};
            view.CoreWebView2.DownloadStarting+=(s,e)=>{
                using(var dialog=new SaveFileDialog{FileName=Path.GetFileName(e.ResultFilePath),OverwritePrompt=true}){if(dialog.ShowDialog(this)==DialogResult.OK)e.ResultFilePath=dialog.FileName;else e.Cancel=true;}
            };
    }
    async Task NavigateToApp(){
        var core=view.CoreWebView2;
        var navigation=new TaskCompletionSource<CoreWebView2NavigationCompletedEventArgs>();
        EventHandler<CoreWebView2NavigationCompletedEventArgs> completed=(s,e)=>navigation.TrySetResult(e);
        core.NavigationCompleted+=completed;
        try{
            view.BringToFront();
            core.Navigate(origin+"/");
            Trace("Navigating to app");
            if(await Task.WhenAny(navigation.Task,Task.Delay(18000))!=navigation.Task)throw new TimeoutException("界面加载超时。");
            var result=await navigation.Task;
            Trace("Navigation completed: "+result.IsSuccess);
            if(!result.IsSuccess)throw new InvalidOperationException("界面加载失败："+result.WebErrorStatus);
            loading.Hide();
        }finally{core.NavigationCompleted-=completed;}
    }
    async Task StartLocalServer(){
        var psi=new ProcessStartInfo {
            FileName=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),"WindowsPowerShell","v1.0","powershell.exe"),
            Arguments="-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \""+Path.Combine(app,"server.ps1")+"\" -NoBrowser -DataRoot \""+Path.Combine(root,"data")+"\"",
            WorkingDirectory=app,UseShellExecute=false,CreateNoWindow=true,WindowStyle=ProcessWindowStyle.Hidden,RedirectStandardOutput=true,RedirectStandardError=true
        };
        using(var owner=Process.GetCurrentProcess())
            psi.Arguments+=" -ParentProcessId "+owner.Id+" -ParentStartTicks "+owner.StartTime.ToUniversalTime().Ticks;
        if(validationMarks>0&&validationMarks<=5)psi.Arguments+=" -ValidationMarks "+validationMarks;
        var child=new Process{StartInfo=psi};
        server=child;
        try {
            child.Start();
            Trace("Started local server PID="+child.Id);
            var urlTask=child.StandardOutput.ReadLineAsync();
            if(await Task.WhenAny(urlTask,Task.Delay(20000))!=urlTask)throw new TimeoutException("本机服务启动超时。");
            string line=await urlTask;
            if(line==null||!line.StartsWith("RELIC_URL=http://127.0.0.1:")){
                string error=child.HasExited?await child.StandardError.ReadToEndAsync():"";
                throw new InvalidOperationException("本机服务未能启动。"+error);
            }
            origin=line.Substring("RELIC_URL=".Length).TrimEnd('/');
            child.BeginErrorReadLine();
            child.Exited+=LocalServerExited;
            child.EnableRaisingEvents=true;
            Trace("Local server ready");
        } catch {
            try{if(!child.HasExited)child.Kill();}catch{}
            child.Dispose();
            if(ReferenceEquals(server,child))server=null;
            throw;
        }
    }
    void LocalServerExited(object sender,EventArgs e){
        if(testing||closing||starting||!ReferenceEquals(server,sender)||!IsHandleCreated)return;
        try{BeginInvoke(new Action(RecoverLocalServer));}catch(InvalidOperationException){}
    }
    async void RecoverLocalServer(){
        if(closing||recoveringServer)return;
        recoveringServer=true;
        loading.Text="正在恢复本机服务，已确认的强化记录会保留。";
        loading.Show();loading.BringToFront();
        try{
            while(!closing){
                await Task.Delay(3000);
                if(closing)return;
                try{
                    if(server==null||server.HasExited){
                        if(server!=null)server.Dispose();
                        await StartLocalServer();
                    }
                    if(closing)return;
                    if(server==null||server.HasExited)continue;
                    await CreateView();
                    await NavigateToApp();
                    return;
                }catch(Exception e){
                    loading.Text="本机服务恢复中，将继续重试。\n"+e.Message;
                }
            }
        }finally{recoveringServer=false;}
    }
    void Trace(string text){if(testing&&report!=null)File.AppendAllText(report,text+"\n");}
    void FocusGame(){
        try{
            var ids=Process.GetProcessesByName("StarRail").Select(p=>p.Id).ToArray();
            var handles=new System.Collections.Generic.List<IntPtr>();
            EnumWindows((h,p)=>{uint pid;GetWindowThreadProcessId(h,out pid);if(IsWindowVisible(h)&&ids.Contains((int)pid))handles.Add(h);return true;},IntPtr.Zero);
            if(handles.Count==1){if(IsIconic(handles[0]))ShowWindow(handles[0],9);SetForegroundWindow(handles[0]);}
        }catch{}
    }
    void OpenExternal(string url){
        if(testing)return;Uri u;
        if(!Uri.TryCreate(url,UriKind.Absolute,out u)||u.Scheme!="https")return;
        string[] hosts={"github.com","fribbels.github.io","developer.microsoft.com","learn.microsoft.com","www.nasa.gov"};
        if(!hosts.Contains(u.Host))return;
        try{Process.Start(new ProcessStartInfo(url){UseShellExecute=true});}catch(Exception e){MessageBox.Show(e.Message,"无法打开链接");}
    }
    async Task SelfTest(string version){
        try{
            await view.CoreWebView2.ExecuteScriptAsync("globalThis.__desktopHealth='pending';(async()=>{if(!globalThis.AccountRoster||document.getElementById('galleryBtn')||!document.getElementById('rosterBtn')||!globalThis.RelicDesk||!globalThis.UpgradeFlow||!globalThis.LOCAL_CONFIG)throw Error('UI globals missing');const r=await fetch('/api/health',{headers:{'X-Relic-Token':LOCAL_CONFIG.token}});const h=await r.json();if(h.version!=='1.7.5')throw Error('health');if(RelicDesk.settings.average!==80||!RelicDesk.settings.allowUnlockLowPotential||HSRBackgroundData.length!==59)throw Error('cleanup policy or artwork');const m=document.getElementById('mode');m.value='upgrade';m.dispatchEvent(new Event('change'));if(document.getElementById('markBtn').textContent!=='开始强化并弃置')throw Error('upgrade mode');if(document.documentElement.lang!=='zh-CN')throw Error('language');globalThis.__desktopHealth='ok';document.getElementById('demoBtn').click();})().catch(e=>globalThis.__desktopHealth=e.message)");
            // ExecuteScriptAsync doesn't await JavaScript promises; poll a concrete result.
            string demo="";
            for(int i=0;i<100;i++){await Task.Delay(150);demo=await view.CoreWebView2.ExecuteScriptAsync("JSON.stringify({ready:!!RelicDesk.result,count:RelicDesk.result?.rows.length,quick:!!QuickFlow,token:!!LOCAL_CONFIG.token,health:globalThis.__desktopHealth})");if(demo.Contains("112"))break;}
            if(!demo.Contains("112")||!demo.Contains("ok"))throw new Exception("示例评分或桌面界面自检失败："+demo);
            await view.CoreWebView2.ExecuteScriptAsync("globalThis.__numericTest='pending';(async()=>{const images=['+15','705','55','6','5.1%','16'].map(text=>{const c=document.createElement('canvas');c.width=260;c.height=120;const g=c.getContext('2d');g.fillStyle='white';g.fillRect(0,0,260,120);g.fillStyle='black';g.font='bold 48px Arial';g.fillText(text,30,80);return c.toDataURL();});const r=await NumericOcr.resolve({mainstat:'HP',substats:[{key:'ATK'},{key:'SPD'},{key:'CRIT DMG'},{key:'DEF'}],preview_substats:[],numericImages:images});if(r.level!==15||r.mainstat_value!==705||r.substats[2].value!==5.1)throw Error('numeric values');globalThis.__numericTest='ok';})().catch(e=>globalThis.__numericTest=e.message)");
            string numeric="";for(int i=0;i<100;i++){await Task.Delay(100);numeric=await view.CoreWebView2.ExecuteScriptAsync("globalThis.__numericTest");if(numeric!="\"pending\"")break;}if(numeric!="\"ok\"")throw new Exception("离线数字识别自检失败："+numeric);
            string layout=await view.CoreWebView2.ExecuteScriptAsync("JSON.stringify({visible:document.getElementById('stopBtn').getBoundingClientRect().bottom<=innerHeight,background:document.getElementById('characterBackground').naturalWidth>0,count:HSRBackgroundData.length,width:innerWidth,height:innerHeight})");
            if(!layout.Contains("true")||layout.Contains("false"))throw new Exception("界面布局或角色背景自检失败："+layout);
            if(screenshot!=null){Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(screenshot)));using(var file=File.Create(screenshot))await view.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png,file);}
            if(report!=null)File.WriteAllText(report,"PASS\nWebView2="+version+"\nDemo="+demo+"\nLayout="+layout+"\nOfflineNumeric="+numeric+"\nBundledReliquary="+File.Exists(Path.Combine(app,"tools","reliquary-archiver-pktmon-x64.exe"))+"\nNo game capture or mouse input was invoked.\n");
            Close();
        }catch(Exception e){Fail(e);}
    }
    void Fail(Exception e){
        ExitCode=1;if(testing){if(report!=null)File.WriteAllText(report,"FAIL\n"+e);Close();}
        else{loading.Text="启动失败："+e.Message+"\n请重新打开，或到 GitHub 提交此信息。";loading.BringToFront();}
    }
    async void OnClosing(object sender,FormClosingEventArgs e){
        if(closed)return;e.Cancel=true;if(closing)return;closing=true;
        try{
            if(view!=null&&view.CoreWebView2!=null){
                var request=view.CoreWebView2.ExecuteScriptAsync("Promise.resolve(globalThis.RelicBackground?.flush?.()).catch(()=>{}).then(()=>fetch('/api/exit',{method:'POST',headers:{'X-Relic-Token':LOCAL_CONFIG.token}})).catch(()=>{});");
                if(await Task.WhenAny(request,Task.Delay(1500))==request)await request;
            }
            if(server!=null&&!server.HasExited){var deadline=DateTime.UtcNow.AddSeconds(2);while(!server.HasExited&&DateTime.UtcNow<deadline)await Task.Delay(100);}
        }catch{}finally{
            if(view!=null)view.Dispose();if(server!=null)server.Dispose();closed=true;Close();
        }
    }
 }
}
