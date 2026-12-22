using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Markup;
using System.Windows.Threading;
using System.Net.Http;
using System.IO;
using System.Diagnostics;
using System.Web.Script.Serialization;
using System.Reflection;
using Forms=System.Windows.Forms;
using MediaPlayer=Windows.Media.Playback.MediaPlayer;
class Player{
 Window w;Forms.NotifyIcon tray;MediaPlayer audio;Slider vol;
 Spotify spotify=new Spotify();string title="",artist="";bool busy,fetching;
 #if TEST
 bool preview;
 #endif
 DispatcherTimer timeout=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(500)};
 HttpClient http=new HttpClient{Timeout=TimeSpan.FromSeconds(10)};
 FrameworkElement E(string name){return (FrameworkElement)w.FindName(name);}
 Button B(string name){return (Button)E(name);}
 void On(string name,Action a){B(name).Click+=delegate{a();};}
 void Show(string name,bool visible){E(name).Visibility=visible?Visibility.Visible:Visibility.Collapsed;}
 void Label(string name,string text){var t=(TextBlock)E(name);t.Text=text;t.ToolTip=text;}
 void Say(string text){Label("Notice",text);Show("Notice",text!="");}
 void Place(){var r=SystemParameters.WorkArea;w.Left=r.Right-w.Width-12;w.Top=Math.Max(r.Top,r.Bottom-w.ActualHeight-12);}
 void Open(){w.Show();Place();w.Activate();}
 void Setup(bool show){Show("Main",!show);Show("Setup",show);Show("Guide",!spotify.Linked);B("Connect").Content=spotify.Linked?"Disconnect Spotify":"Connect Spotify";Say("");}
 void Link(string url){try{Process.Start(url);}catch{Say("Could not launch your browser.");}}
 void Search(string s){Link("https://open.spotify.com/search/"+Uri.EscapeDataString(s));}
 void Volume(){if(audio!=null)audio.Volume=vol.Value/100;Label("Level",Math.Round(vol.Value)+"%");B("Mute").Content=vol.Value==0?"\uE74F":"\uE767";}
 void Stop(){timeout.Stop();var old=audio;audio=null;if(old!=null)old.Dispose();B("Play").Content="▶   Play live";}
 void Failed(){Stop();Say("Stream unavailable. Check your connection and press Play live to retry.");}
 int waiting;
 void CheckAudio(){
 if(audio==null)return;
 try{
 var state=audio.PlaybackSession.PlaybackState;
 if(state==Windows.Media.Playback.MediaPlaybackState.Playing){waiting=0;B("Play").Content="■   Stop";}
 else if(++waiting>=36)Failed();
 else B("Play").Content="■   Tuning…";
 }catch{Failed();}
 }
 void Toggle(){
 Say("");if(audio!=null){Stop();return;}
 try{
 var m=audio=new MediaPlayer();Volume();B("Play").Content="■   Tuning…";
 waiting=0;timeout.Start();m.Source=Windows.Media.Core.MediaSource.CreateFromUri(new Uri("https://onair.wfuv.org/onair-hi"));m.Play();
 }catch{Failed();}
 }
 async void Act(string s,string a,bool follow){
 if(busy)return;
 if(!spotify.Linked){Setup(true);Say("After connecting, choose the song or artist again. Recent songs are under Recently played.");return;}
 busy=true;Say("Looking up "+(follow?a:s)+"…");
 try{await spotify.Save(s,a,follow);Say(follow?"Following "+a+" on Spotify.":"Saved "+s+" to Liked Songs.");}
 catch(Exception e){Say(e.Message);}finally{busy=false;}
 }
 void Past(string s,string a){
 var list=(StackPanel)E("History");if(list.Children.Count==1&&list.Children[0] is TextBlock)list.Children.Clear();
 var row=new DockPanel{Margin=new Thickness(0,3,0,3)};
 foreach(bool f in new[]{true,false}){
 var btn=new Button{Content=f?"＋":"♡",Width=36,ToolTip=f?"Follow "+a:"Like "+s,Margin=new Thickness(4,0,0,0)};
 btn.Click+=delegate{Act(s,a,f);};DockPanel.SetDock(btn,Dock.Right);row.Children.Add(btn);}
 var lookup=new Button{Background=Brushes.Transparent,HorizontalContentAlignment=HorizontalAlignment.Left,ToolTip="Search Spotify",Content=new TextBlock{Text=s+"\n"+a,Width=244,TextTrimming=TextTrimming.CharacterEllipsis,FontSize=13}};
 lookup.Click+=delegate{Search(s+" "+a);};row.Children.Add(lookup);list.Children.Insert(0,row);if(list.Children.Count>4)list.Children.RemoveAt(4);
 }
 // A wfuv-menubar:// link, or "show" when someone opens the app again while it's running.
 void Receive(string text){
 Open();Uri url;
 if(!Uri.TryCreate(text,UriKind.Absolute,out url)||url.Scheme!=Links.scheme)return;
 if(url.Host=="callback"){spotify.Return(url);return;}
 var id=System.Web.HttpUtility.ParseQueryString(url.Query)["client"]??"";
 if(url.Host!="connect"||!Spotify.IsId(id)||busy)return;
 Setup(true);
 if(spotify.Linked){Say("Spotify is already connected. To use this invite, disconnect first, then open the link again.");return;}
 ((TextBox)E("Client")).Text=id;Say("Someone invited you to save music to Spotify. Only continue if you know who sent the link. Choose Connect Spotify to approve it on Spotify's site.");
 }
 Release newest;bool updating;
 async void CheckUpdates(bool asked){
 if(updating)return;if(asked)Say("Checking for updates…");
 try{
 newest=await Updater.Find();Show("Update",newest!=null);
 if(newest!=null)B("Update").Content="Update to version "+newest.Number;
 if(asked)Say(newest!=null?"Version "+newest.Number+" is ready to install.":"You have the latest version, "+Updater.Current+".");
 }catch{if(asked)Say("Couldn't reach GitHub to look for updates. Try again later.");}
 }
 async void InstallUpdate(){
 if(updating||newest==null)return;updating=true;B("Update").IsEnabled=false;Say("Downloading the update…");
 try{await Updater.Install(newest);Updater.Restart();Exit();}
 catch(Exception e){Say(e.Message);updating=false;B("Update").IsEnabled=true;}
 }
 void Update(string data){
 dynamic feed=new JavaScriptSerializer().DeserializeObject(data);dynamic live=feed["live"];
 string s=(live["title"]??"").Trim(),a=(live["artist"]??"").Trim();
 if(live["event_type"]!="MUSIC"||s==""||a==""){s="";a="";}
 if(title!=""&&(title!=s||artist!=a))Past(title,artist);
 title=s;artist=a;Label("Song",s==""?"WFUV Radio":s);Label("Artist",a==""?"90.7 FM · New York":a);
 B("Search").IsEnabled=B("Save").IsEnabled=B("Follow").IsEnabled=s!="";
 if(tray!=null){string tip="WFUV • "+(s==""?"90.7 FM":s+" / "+a);tray.Text=tip.Substring(0,Math.Min(63,tip.Length));}
 }
 async void Fetch(){
 if(fetching)return;fetching=true;
 try{Update(await http.GetStringAsync("https://wfuv.org/playlist/now-playing?t="+DateTimeOffset.UtcNow.ToUnixTimeSeconds()/15));}
 catch{Label("Artist","Song details unavailable · Retrying…");Label("Song","WFUV Radio");B("Search").IsEnabled=B("Save").IsEnabled=B("Follow").IsEnabled=false;}
 finally{fetching=false;}
 }
 void Run(string[] args){
 #if TEST
 preview=args.Length>0&&args[0]=="--preview";
 #endif
 w=(Window)XamlReader.Load(Assembly.GetExecutingAssembly().GetManifestResourceStream("Player.xaml"));
 var dial=(Canvas)E("Dial");
 for(int i=-23;i<=23;i++){
 double x=160+7*i;bool major=(i+7)%10==0;
 var tick=new Border{Width=i==0?3:1,Height=i==0?26:major?18:10,Background=i==0?Brushes.Coral:major?Brushes.White:Brushes.LightSteelBlue};
 Canvas.SetLeft(tick,x-tick.Width/2);Canvas.SetTop(tick,i==0?0:4);dial.Children.Add(tick);
 if(major){var label=new TextBlock{Text=((907+i)/10).ToString(),FontSize=11,Foreground=Brushes.LightSteelBlue};Canvas.SetLeft(label,x-6);Canvas.SetTop(label,25);dial.Children.Add(label);}
 }
 vol=(Slider)E("Volume");double previous=55;vol.ValueChanged+=delegate{Volume();};Volume();
 On("Mute",delegate{if(vol.Value>0){previous=vol.Value;vol.Value=0;}else vol.Value=previous;});
 On("Play",Toggle);timeout.Tick+=delegate{CheckAudio();};
 On("Station",delegate{Link("https://wfuv.org/playlist");});
 On("Settings",delegate{Setup(!E("Setup").IsVisible);});
 On("Back",delegate{Setup(false);});
 On("Dashboard",delegate{Link("https://developer.spotify.com/dashboard");});
 On("Copy",delegate{try{Clipboard.SetText(Spotify.callback);Say("Redirect URI copied.");}catch{Say("Clipboard busy. Try again.");}});
 On("Connect",async delegate{
 if(busy)return;busy=true;B("Connect").IsEnabled=false;
 try{if(spotify.Linked){spotify.Forget();Setup(true);Say("Disconnected.");}else{Say("Finish signing in in your browser.");await spotify.Login(((TextBox)E("Client")).Text.Trim());Setup(false);Say("Spotify connected.");Open();}}
 catch(Exception e){Say(e.Message);}finally{busy=false;B("Connect").IsEnabled=true;}
 });
 On("Save",delegate{Act(title,artist,false);});On("Follow",delegate{Act(title,artist,true);});
 On("Search",delegate{Search(title+" "+artist);});
 On("Recent",delegate{bool expand=!E("History").IsVisible;Show("History",expand);B("Recent").Content=expand?"Recently played  ⌃":"Recently played  ⌄";});
 On("Update",InstallUpdate);On("Updates",delegate{CheckUpdates(true);});
 On("HideBtn",w.Hide);On("Quit",Exit);
 w.KeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Escape)w.Hide();};
 w.SizeChanged+=delegate{Place();};
 #if TEST
 if(preview){
 Update(File.ReadAllText("feed"));var root=(FrameworkElement)w.Content;root.Measure(new Size(380,1000));root.Arrange(new Rect(0,0,380,root.DesiredSize.Height));root.UpdateLayout();
 var bmp=new RenderTargetBitmap(760,(int)root.ActualHeight*2,192,192,PixelFormats.Pbgra32);bmp.Render(root);
 var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(bmp));using(var f=File.Create("Preview.png"))png.Save(f);return;}
 vol.Value=0; Toggle(); w.Dispatcher.BeginInvoke(new Action(Fetch));
 var test=new DispatcherTimer{Interval=TimeSpan.FromSeconds(7)};
 test.Tick+=delegate{Console.WriteLine(title+" / "+artist+" / "+B("Play").Content+" / "+audio.PlaybackSession.Position);Stop();Application.Current.Shutdown();};
 test.Start();Application.Current.Run();return;
 #else
 tray=new Forms.NotifyIcon{Text="WFUV 90.7 FM",Icon=System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location),Visible=true};
 tray.MouseClick+=(o,e)=>{if(e.Button==Forms.MouseButtons.Left)Open();};
 var menu=new Forms.ContextMenuStrip();menu.Items.Add("Show WFUV",null,delegate{Open();});menu.Items.Add("Play / stop",null,delegate{Toggle();});menu.Items.Add("Quit",null,delegate{Exit();});tray.ContextMenuStrip=menu;
 w.Closed+=delegate{Stop();tray.Dispose();};w.Closing+=(o,e)=>{if(!quitting){e.Cancel=true;w.Hide();}};
 w.Deactivated+=delegate{if(!E("Setup").IsVisible)w.Hide();};
 B("Search").IsEnabled=B("Save").IsEnabled=B("Follow").IsEnabled=false;
 var timer=new DispatcherTimer{Interval=TimeSpan.FromSeconds(15)};timer.Tick+=delegate{Fetch();};timer.Start();
 var daily=new DispatcherTimer{Interval=TimeSpan.FromDays(1)};daily.Tick+=delegate{CheckUpdates(false);};daily.Start();
 w.Dispatcher.BeginInvoke(new Action(delegate{Open();Fetch();CheckUpdates(false);Links.Listen(Receive);if(args.Length>0&&IsLink(args[0]))Receive(args[0]);}));Application.Current.Run(w);
 #endif
 }
 bool quitting;
 void Exit(){quitting=true;w.Close();}
 static bool IsLink(string s){return s.StartsWith(Links.scheme+":",StringComparison.OrdinalIgnoreCase);}
 [STAThread]public static void Main(string[] args){
 System.Net.ServicePointManager.SecurityProtocol=System.Net.SecurityProtocolType.Tls12;
 #if TEST
 if(args.Length>0&&args[0]=="--update"){
 try{var found=Updater.Find().Result;if(found!=null)Updater.Install(found).Wait();Console.WriteLine(found==null?"No update":"Updated to "+found.Number);}
 catch(AggregateException e){Console.WriteLine("Refused: "+e.InnerException.Message);}
 return;}
 #else
 if(!Links.First(args.Length>0&&args[0]=="--updated")){Links.Send(args.Length>0&&IsLink(args[0])?args[0]:"show");return;}
 Links.Register();Updater.CleanUp();
 #endif
 new Application();new Player().Run(args);
 }
}




