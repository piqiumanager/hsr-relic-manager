// Purpose-limited native input: only a selected StarRail client, grid clicks,
// fixed inventory controls, B/A/D/S navigation, and scrolling. No salvage action.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public sealed class RelicWindow {
  public IntPtr Handle; public int X,Y,Width,Height; public int ProcessId;
}
public static class RelicNative {
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L,T,R,B; }
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X,Y; }
  [StructLayout(LayoutKind.Sequential)] struct MI { public int dx,dy; public uint mouseData,dwFlags,time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct KI { public ushort key,scan; public uint flags,time; public IntPtr extra; }
  [StructLayout(LayoutKind.Explicit)] struct IU { [FieldOffset(0)] public MI mouse; [FieldOffset(0)] public KI keyboard; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public IU u; }
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out RECT r);
  [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h,ref POINT p);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h,int command);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,IntPtr p);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint from,uint to,bool attach);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll",SetLastError=true)] static extern uint SendInput(uint n,INPUT[] input,int size);
  [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public static bool StopPressed() { return (GetAsyncKeyState(0x77)&0x8000)!=0; }
  public static RelicWindow FindGame() {
    var games=new List<Process>();
    foreach(var p in Process.GetProcessesByName("StarRail")) if(p.MainWindowHandle!=IntPtr.Zero)games.Add(p);
    if(games.Count!=1)throw new Exception("请只打开一个 Windows 本地星穹铁道客户端，并进入遗器背包。");
    var process=games[0];var h=process.MainWindowHandle;
    if(IsIconic(h))throw new Exception("游戏已最小化，请打开遗器背包后重试。");
    RECT r;POINT pt=new POINT();
    if(!GetClientRect(h,out r)||!ClientToScreen(h,ref pt))throw new Exception("无法读取游戏窗口位置。");
    if(r.R<960||r.B<540)throw new Exception("请使用至少 960×540 的游戏窗口。");
    return new RelicWindow {Handle=h,X=pt.X,Y=pt.Y,Width=r.R,Height=r.B,ProcessId=process.Id};
  }
  public static void Activate(RelicWindow w) {
    if(IsIconic(w.Handle))ShowWindow(w.Handle,9);
    var deadline=DateTime.UtcNow.AddSeconds(25);
    while(GetForegroundWindow()!=w.Handle&&DateTime.UtcNow<deadline){
      if(StopPressed())throw new OperationCanceledException("已按 F8 停止。");
      SetForegroundWindow(w.Handle);
      uint current=GetCurrentThreadId(),foreground=GetWindowThreadProcessId(GetForegroundWindow(),IntPtr.Zero);bool attached=false;
      try{if(foreground!=0&&foreground!=current)attached=AttachThreadInput(current,foreground,true);SetForegroundWindow(w.Handle);}finally{if(attached)AttachThreadInput(current,foreground,false);}
      Thread.Sleep(250);
    }
    if(GetForegroundWindow()!=w.Handle)throw new Exception("Windows 暂未允许切换到游戏。请点击一次游戏窗口，再开始标记。");
    Thread.Sleep(350);
    Guard(w);
  }
  public static bool FiveStarPanel(Bitmap b){int gold=0;for(int y=0;y<b.Height;y+=3)for(int x=0;x<b.Width;x+=3){var p=b.GetPixel(x,y);if(p.R>100&&p.G>65&&p.R>p.G*1.1&&p.G>p.B*1.1)gold++;}return gold>Math.Ceiling(b.Width/3.0)*Math.Ceiling(b.Height/3.0)*.35;}
  public static Bitmap NumericOcrImage(Bitmap b,int threshold){
    double low=0,high=255;
    if(threshold<0){var lightness=new double[b.Width*b.Height];for(int y=0;y<b.Height;y++)for(int x=0;x<b.Width;x++){var p=b.GetPixel(x,y);lightness[y*b.Width+x]=.2126*p.R+.7152*p.G+.0722*p.B;}Array.Sort(lightness);low=lightness[(int)(lightness.Length*.25)];high=lightness[Math.Min(lightness.Length-1,(int)(lightness.Length*.997))];}
    using(var mask=new Bitmap(b.Width,b.Height,PixelFormat.Format32bppArgb)){
      for(int y=0;y<b.Height;y++)for(int x=0;x<b.Width;x++){var p=b.GetPixel(x,y);double light=.2126*p.R+.7152*p.G+.0722*p.B;int value=threshold<0?(high-low<20?255:255-(int)Math.Max(0,Math.Min(255,(light-low)*255/(high-low)))):(light>threshold?0:255);mask.SetPixel(x,y,Color.FromArgb(value,value,value));}
      var output=new Bitmap(b.Width*3+60,b.Height*3+60,PixelFormat.Format32bppArgb);using(var g=Graphics.FromImage(output)){g.Clear(Color.White);g.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.NearestNeighbor;g.DrawImage(mask,new Rectangle(30,30,b.Width*3,b.Height*3));}return output;
    }
  }
  public static Bitmap MainStatOcrImage(Bitmap crop,int minLight,int colorGap,bool warm) {
    const int scale=2,padding=20;
    var output=new Bitmap(crop.Width*scale+padding*2,crop.Height*scale+padding*2,PixelFormat.Format32bppArgb);
    using(var g=Graphics.FromImage(output)) {
      g.Clear(Color.White);
      for(int y=0;y<crop.Height;y++)for(int x=0;x<crop.Width;x++) {
        var p=crop.GetPixel(x,y);
        int high=Math.Max(p.R,Math.Max(p.G,p.B)),low=Math.Min(p.R,Math.Min(p.G,p.B));
        bool foreground=warm?p.R>=minLight&&p.R-p.G>=colorGap&&p.G-p.B>=colorGap:low>=minLight&&high-low<=colorGap;
        if(foreground)
          g.FillRectangle(Brushes.Black,padding+x*scale,padding+y*scale,scale,scale);
      }
    }
    return output;
  }
  public static Bitmap UidDigitsImage(Bitmap frame,int spread) {
    if(frame.Width!=1920||frame.Height!=1080||(spread!=10&&spread!=20))throw new Exception("UID 数字区域参数不符合固定布局。");
    using(var footer=Crop(frame,20,1028,365,48))using(var enlarged=new Bitmap(730,96,PixelFormat.Format32bppArgb)) {
      using(var g=Graphics.FromImage(enlarged)){g.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;g.DrawImage(footer,new Rectangle(0,0,730,96));}
      var result=new Bitmap(240,100,PixelFormat.Format32bppArgb);using(var g=Graphics.FromImage(result))g.Clear(Color.White);
      for(int y=0;y<60;y++)for(int x=0;x<200;x++){var p=enlarged.GetPixel(x+100,y+24);int high=Math.Max(p.R,Math.Max(p.G,p.B)),low=Math.Min(p.R,Math.Min(p.G,p.B));result.SetPixel(x+20,y+20,high-low<=spread&&low>120?Color.Black:Color.White);}
      return result;
    }
  }
  public static void TapNavigation(RelicWindow w,string key) {
    Guard(w);ushort vk;
    switch(key){case "B":vk=0x42;break;case "A":vk=0x41;break;case "D":vk=0x44;break;case "S":vk=0x53;break;case "Escape":vk=0x1B;break;default:throw new Exception("不允许的导航按键。");}
    var inputs=new INPUT[2];inputs[0].type=inputs[1].type=1;inputs[0].u.keyboard.key=inputs[1].u.keyboard.key=vk;inputs[1].u.keyboard.flags=2;
    var down=new INPUT[]{inputs[0]};var up=new INPUT[]{inputs[1]};
    if(SendInput(1,down,Marshal.SizeOf(typeof(INPUT)))!=1)throw new Exception("导航按键未发送，已停止。");
    uint released=0;try{Thread.Sleep(90);}finally{released=SendInput(1,up,Marshal.SizeOf(typeof(INPUT)));}
    if(released!=1)throw new Exception("导航按键未释放，已停止。");Guard(w);
  }
  public static bool ClearlyUnlocked(Bitmap b) {
    return LockState(b)==0;
  }
  public static int LockState(Bitmap b){
    if(b.Width<20||b.Height<20)return -1;
    int white=0,dark=0,total=0;double cx=(b.Width-1)/2.0,cy=(b.Height-1)/2.0,r=Math.Min(b.Width,b.Height)*.34;
    for(int y=0;y<b.Height;y++)for(int x=0;x<b.Width;x++){if((x-cx)*(x-cx)+(y-cy)*(y-cy)>r*r)continue;total++;var p=b.GetPixel(x,y);if(p.R>210&&p.G>210&&p.B>210)white++;if(p.R<90&&p.G<90&&p.B<90)dark++;}
    double light=(double)white/total,black=(double)dark/total;
    // Locked: filled pale disk with a dark padlock. Unlocked: pale glyph on the game banner.
    if(light>.40&&black>.055)return 1;
    if(light>.045&&light<.40&&black<.055)return 0;
    return -1;
  }
  static double MedianEdge(Bitmap b,int y,int left,int right){
    var values=new double[right-left];for(int x=left;x<right;x++){var a=b.GetPixel(x,y);var c=b.GetPixel(x,y+1);values[x-left]=(Math.Abs(a.R-c.R)+Math.Abs(a.G-c.G)+Math.Abs(a.B-c.B))/3.0;}
    Array.Sort(values);return values[values.Length/2];
  }
  // Based on HSR-Scanner's equipped_frame_present (GPL-3.0); search the footer
  // border pair, independent of character portraits and unreliable label OCR.
  public static int EquippedFooterState(Bitmap panel){
    if(panel.Width<440||panel.Height<850)throw new Exception("装备状态区域不完整。");
    int first=(int)(panel.Height*.78),last=(int)(panel.Height*.86);bool uncertain=false;
    for(int y=first;y<last;y++){
      double top=Math.Min(MedianEdge(panel,y,30,130),MedianEdge(panel,y,340,430));if(top<26)continue;
      for(int next=y+25;next<Math.Min(y+60,panel.Height-1);next++){
        double bottom=Math.Min(MedianEdge(panel,next,30,130),MedianEdge(panel,next,340,430));
        if(top>=32&&bottom>=32)return 1;if(bottom>=26)uncertain=true;
      }
    }
    return uncertain?-1:0;
  }
  public static void Guard(RelicWindow w) {
    if(StopPressed())throw new OperationCanceledException("已按 F8 停止。");
    var now=FindGame();
    if(now.Handle!=w.Handle||now.Width!=w.Width||now.Height!=w.Height||now.X!=w.X||now.Y!=w.Y)throw new Exception("游戏窗口或分辨率发生变化，已停止。");
    if(GetForegroundWindow()!=w.Handle)throw new Exception("游戏失去前台焦点，已停止。请回到背包后重新运行。");
  }
  public static Bitmap Capture(RelicWindow w) {
    Guard(w);var b=new Bitmap(w.Width,w.Height,PixelFormat.Format32bppArgb);
    try {using(var g=Graphics.FromImage(b))g.CopyFromScreen(w.X,w.Y,0,0,b.Size,CopyPixelOperation.SourceCopy);return b;}catch{b.Dispose();throw;}
  }
  static void SendMouse(RelicWindow w,int x,int y,uint flags,uint data) {
    Guard(w);if(x<0||y<0||x>=w.Width||y>=w.Height)throw new Exception("点击位置超出游戏窗口。");
    SetCursorPos(w.X+x,w.Y+y);Thread.Sleep(35);Guard(w);
    var a=new INPUT[1];a[0].type=0;a[0].u.mouse.dwFlags=flags;a[0].u.mouse.mouseData=data;
    if(SendInput(1,a,Marshal.SizeOf(typeof(INPUT)))!=1)throw new Exception("游戏没有接受鼠标操作，请以管理员权限启动标记。");
  }
  static void ClickAt(RelicWindow w,int x,int y) {
    Guard(w);if(x<0||y<0||x>=w.Width||y>=w.Height)throw new Exception("点击位置超出游戏窗口。");
    SetCursorPos(w.X+x,w.Y+y);Thread.Sleep(35);Guard(w);
    var down=new INPUT[1];down[0].u.mouse.dwFlags=2;var up=new INPUT[1];up[0].u.mouse.dwFlags=4;
    if(SendInput(1,down,Marshal.SizeOf(typeof(INPUT)))!=1)throw new Exception("鼠标按下未执行，已停止。");
    uint released=0;try{Thread.Sleep(90);}finally{released=SendInput(1,up,Marshal.SizeOf(typeof(INPUT)));}
    if(released!=1)throw new Exception("鼠标释放未完整执行，已停止。");Guard(w);
  }
  public static void ClickGrid(RelicWindow w,int x,int y) { ClickAt(w,x,y); }
  public static void ClickDiscard(RelicWindow w,int x,int y) { ClickAt(w,x,y); }
  public static void ClickVerifiedControl(RelicWindow w,int x,int y) { ClickAt(w,x,y); }
  public static void HoverControl(RelicWindow w,int x,int y) { Guard(w);if(x<0||y<0||x>=w.Width||y>=w.Height)throw new Exception("悬停位置越界。");SetCursorPos(w.X+x,w.Y+y);Thread.Sleep(400);Guard(w); }
  static bool WhitePixel(Color p){return p.R>185&&p.G>185&&p.B>185&&Math.Abs(p.R-p.B)<45;}
  public static int CountEmptyMaterialSlots(Bitmap b){
    var centers=new List<Point>();
    for(int y=15;y<b.Height-15;y++)for(int x=15;x<b.Width-15;x++){
      if(!WhitePixel(b.GetPixel(x,y)))continue;
      int l=x,r=x,t=y,d=y;
      while(l>0&&x-l<45&&WhitePixel(b.GetPixel(l-1,y)))l--;while(r<b.Width-1&&r-x<45&&WhitePixel(b.GetPixel(r+1,y)))r++;
      if(r-l<12||r-l>44)continue;
      while(t>0&&y-t<45&&WhitePixel(b.GetPixel(x,t-1)))t--;while(d<b.Height-1&&d-y<45&&WhitePixel(b.GetPixel(x,d+1)))d++;
      if(d-t<12||d-t>44||Math.Abs((l+r)/2-x)>4||Math.Abs((t+d)/2-y)>4)continue;
      var p=new Point((l+r)/2,(t+d)/2);if(centers.Exists(q=>Math.Abs(q.X-p.X)<25&&Math.Abs(q.Y-p.Y)<25))continue;centers.Add(p);
    }
    if(centers.Count!=8)return centers.Count;
    centers.Sort((a,c)=>a.Y.CompareTo(c.Y));
    for(int i=0;i<4;i++)if(Math.Abs(centers[i].Y-centers[0].Y)>18||Math.Abs(centers[i+4].Y-centers[4].Y)>18)return -1;
    if(centers[4].Y-centers[0].Y<50)return -1;return 8;
  }
  // Only the character portrait rail may be dragged; release even after a focus/cancel failure.
  public static void DragRosterBar(RelicWindow w,bool forward) {
    int start=forward?1360:700,end=forward?700:1040;Guard(w);SetCursorPos(w.X+start,w.Y+65);Thread.Sleep(35);Guard(w);
    var down=new INPUT[1];down[0].u.mouse.dwFlags=2;var up=new INPUT[1];up[0].u.mouse.dwFlags=4;
    if(SendInput(1,down,Marshal.SizeOf(typeof(INPUT)))!=1)throw new Exception("角色顶栏拖动未按下。");
    uint released=0;try{for(int i=1;i<=25;i++){Guard(w);SetCursorPos(w.X+start+(end-start)*i/25,w.Y+65);Thread.Sleep(20);}Thread.Sleep(300);}finally{released=SendInput(1,up,Marshal.SizeOf(typeof(INPUT)));}
    if(released!=1)throw new Exception("角色顶栏拖动未释放。");Guard(w);
  }
  static double RosterLight(Bitmap b,int x,int y){var p=b.GetPixel(x,y);return (p.R*3+p.G*6+p.B)/10.0;}
  public static bool HasRosterOverviewButton(Bitmap frame) {
    if(frame.Width!=1920||frame.Height!=1080)return false;
    // The detail page's 48px circular button contains three dark tiles and a pale top-right tile.
    int[,] dark={{58,999},{57,1011},{70,1011},{61,1002},{73,1015}};
    int[,] light={{64,998},{64,1011},{59,1005},{72,1006},{71,999},{65,987},{82,1006},{65,1023},{47,1006}};
    for(int i=0;i<dark.GetLength(0);i++)if(RosterLight(frame,dark[i,0],dark[i,1])>85)return false;
    for(int i=0;i<light.GetLength(0);i++)if(RosterLight(frame,light[i,0],light[i,1])<170)return false;
    return true;
  }
  static int RosterRarityPixel(Color p) {
    if(p.R>=155&&p.G>=116&&p.R>=p.G+15&&p.G>=p.B+22)return 5;
    if(p.R>=115&&p.B>=153&&p.R>=p.G+23&&p.B>=p.R+30)return 4;
    return 0;
  }
  public static int[] RosterGridCards(Bitmap frame) {
    if(frame.Width!=1920||frame.Height!=1080)return new int[0];
    var result=new List<int>();
    foreach(int x in new int[]{96,230,365,499}) {
      int last=-1;
      for(int y=247;y<=930;y++) {
        int line=0,band=0;
        for(int dx=-44;dx<=44;dx+=4) {
          var p=frame.GetPixel(x+dx,y);
          var top=frame.GetPixel(x+dx,y-5);
          if(top.R<105&&top.G<105&&top.B<110)band++;
          bool selection=p.R>=228&&p.G>=228&&p.B>=228;
          if(RosterRarityPixel(p)!=0||selection)line++;
        }
        if(band<16||line<18)continue;
        if(last>=0&&y-last<=6)continue;
        result.Add(x);result.Add(y);last=y;
      }
    }
    return result.ToArray();
  }
  public static int RosterGridCardRarity(Bitmap frame,int x,int bottom) {
    if(frame.Width!=1920||frame.Height!=1080||x<70||x>520||bottom<247||bottom>930)return 0;
    for(int y=bottom-2;y<=bottom+2;y++) {
      int gold=0,purple=0;
      for(int dx=-44;dx<=44;dx+=4) {
        int rarity=RosterRarityPixel(frame.GetPixel(x+dx,y));
        if(rarity==5)gold++;
        if(rarity==4)purple++;
      }
      if(gold>=18)return 5;
      if(purple>=18)return 4;
    }
    if(!RosterGridCardSelected(frame,x,bottom))return 0;
    // The selected card has a white bottom border. Its two colored side bands remain visible.
    int[] goldSides=new int[2],purpleSides=new int[2];
    for(int side=0;side<2;side++)for(int y=bottom-83;y<=bottom-45;y+=2)for(int dx=52;dx<=56;dx+=2) {
      var p=frame.GetPixel(x+(side==0?-dx:dx),y);
      if(p.R>=130&&p.R>=p.G+10&&p.G>=p.B+15)goldSides[side]++;
      if(p.B>=130&&p.R>=p.G+12&&p.B>=p.R+26)purpleSides[side]++;
    }
    if(purpleSides[0]>=24&&purpleSides[1]>=24&&goldSides[0]<=6&&goldSides[1]<=6)return 4;
    // Selection can cover the bottom stripe. Only use its distinctly gold frame when both sides agree.
    if(goldSides[0]>=24&&goldSides[1]>=24&&purpleSides[0]<=6&&purpleSides[1]<=6)return 5;
    return 0;
  }
  public static bool RosterGridCardSelected(Bitmap frame,int x,int bottom) {
    if(frame.Width!=1920||frame.Height!=1080||x<70||x>520||bottom<247||bottom>930)return false;
    int white=0;
    for(int dx=-38;dx<=38;dx+=4) {
      var p=frame.GetPixel(x+dx,bottom+1);
      if(p.R>218&&p.G>218&&p.B>218)white++;
    }
    return white>=15;
  }
  public static string RosterGridPortraitSignature(Bitmap frame,int x,int bottom) {
    if(frame.Width!=1920||frame.Height!=1080||x<70||x>520||bottom<247||bottom>930)return "";
    var signature=new System.Text.StringBuilder();
    for(int y=bottom-105;y<bottom-35;y+=14)for(int col=x-34;col<=x+34;col+=17){
      var p=frame.GetPixel(col,y);
      signature.Append((char)('A'+p.R/64)).Append((char)('A'+p.G/64)).Append((char)('A'+p.B/64));
    }
    return signature.ToString();
  }
  public static bool SameRosterGridPortrait(string a,string b) {
    if(String.IsNullOrEmpty(a)||b==null||a.Length!=b.Length)return false;
    int distance=0;
    for(int i=0;i<a.Length;i++)distance+=Math.Abs(a[i]-b[i]);
    return distance<=8;
  }
  public static int[] RosterGridThumb(Bitmap frame) {
    if(frame.Width!=1920||frame.Height!=1080)return new int[0];
    int bestStart=0,bestLength=0;
    for(int x=568;x<=584;x++){
      int start=0,length=0;
      for(int y=110;y<=945;y++){
        var p=frame.GetPixel(x,y);int hi=Math.Max(p.R,Math.Max(p.G,p.B)),lo=Math.Min(p.R,Math.Min(p.G,p.B));
        if(lo>=155&&hi-lo<=45){if(length==0)start=y;length++;if(length>bestLength){bestLength=length;bestStart=start;}}
        else length=0;
      }
    }
    return bestLength>=30?new int[]{bestStart,bestStart+bestLength-1}:new int[0];
  }
  public static void ScrollRosterGrid(RelicWindow w,int delta) {
    if(delta!=120&&delta!=-120&&delta!=12000)throw new Exception("角色清单滚动幅度无效。");
    SendMouse(w,497,815,0x0800,unchecked((uint)delta));
  }
  public static int[] RosterAvatarSlots(Bitmap b){
    if(b.Width!=1920||b.Height!=1080)throw new Exception("角色顶栏分辨率不符合 1920×1080。");
    var peaks=new List<Tuple<int,double>>();
    for(int x=470;x<=1440;x+=2){double best=0;
      for(int cy=63;cy<=67;cy+=2)for(int r=29;r<=45;r+=2){int edges=0;
        for(int n=0;n<48;n++){double angle=n*Math.PI/24,dx=Math.Cos(angle),dy=Math.Sin(angle);double a=RosterLight(b,x+(int)Math.Round((r-2)*dx),cy+(int)Math.Round((r-2)*dy));double c=RosterLight(b,x+(int)Math.Round((r+2)*dx),cy+(int)Math.Round((r+2)*dy));if(Math.Abs(a-c)>23)edges++;}
        best=Math.Max(best,edges/48.0);
      }
      if(best>=.52)peaks.Add(Tuple.Create(x,best));
    }
    peaks.Sort((a,c)=>c.Item2.CompareTo(a.Item2));var slots=new List<int>();foreach(var p in peaks)if(!slots.Exists(x=>Math.Abs(x-p.Item1)<65))slots.Add(p.Item1);slots.Sort();return slots.ToArray();
  }
  public static void ScrollDown(RelicWindow w,int x,int y) { SendMouse(w,x,y,0x0800,unchecked((uint)-120)); }
  public static void ScrollToTop(RelicWindow w,int x,int y) { for(int i=0;i<12;i++){SendMouse(w,x,y,0x0800,12000);Thread.Sleep(20);} }
  public static Bitmap Crop(Bitmap b,int x,int y,int width,int height) {
    if(x<0||y<0||width<4||height<4||x+width>b.Width||y+height>b.Height)throw new Exception("校准区域超出游戏画面。");
    return b.Clone(new Rectangle(x,y,width,height),PixelFormat.Format32bppArgb);
  }
  public static double Difference(Bitmap a,Bitmap b) {
    using(var aa=new Bitmap(a,new Size(48,32)))using(var bb=new Bitmap(b,new Size(48,32))){
      double sum=0;for(int y=0;y<32;y++)for(int x=0;x<48;x++){var p=aa.GetPixel(x,y);var q=bb.GetPixel(x,y);sum+=Math.Abs(p.R-q.R)+Math.Abs(p.G-q.G)+Math.Abs(p.B-q.B);}
      return sum/(48*32*3);
    }
  }
  public static int RedPixels(Bitmap b) {
    int count=0;for(int y=0;y<b.Height;y++)for(int x=0;x<b.Width;x++){var p=b.GetPixel(x,y);if(p.R>125&&p.R>p.G*1.32&&p.R>p.B*1.25)count++;}return count;
  }
  public static string ImageHash(Bitmap b) {
    using(var small=new Bitmap(b,new Size(32,20))){var text=new System.Text.StringBuilder();for(int y=0;y<20;y++)for(int x=0;x<32;x++){var p=small.GetPixel(x,y);text.Append((char)('A'+(p.R+p.G+p.B)/48));}return text.ToString();}
  }
}
