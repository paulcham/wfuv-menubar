using System;
using System.Net.Http;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Web;
using System.Web.Script.Serialization;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Diagnostics;
using System.Text.RegularExpressions;
class Spotify {
 public const string callback=Links.scheme+"://callback";
 static string file=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"WFUVRadio","session.dat");
 static HttpClient http=new HttpClient{Timeout=TimeSpan.FromSeconds(15)};
 static Encoding utf=Encoding.UTF8;
 string id,refresh,token,state;TaskCompletionSource<string> reply;
 DateTime expiry;
 public bool Linked {get{return !String.IsNullOrEmpty(refresh);}}
 public Spotify(){try{var a=utf.GetString(ProtectedData.Unprotect(File.ReadAllBytes(file),null,DataProtectionScope.CurrentUser)).Split('|');id=a[0];refresh=a[1];}catch{}}
 public void Forget(){File.Delete(file);token=refresh=null;}
 static string Enc(byte[] a){return Convert.ToBase64String(a).TrimEnd('=').Replace('+','-').Replace('/','_');}
 static string Rand(){byte[] a=new byte[32];using(var r=RandomNumberGenerator.Create())r.GetBytes(a);return Enc(a);}
 public static bool IsId(string client){return Regex.IsMatch(client,"^[a-fA-F0-9]{32}$");}
 public async Task Login(string client){
 if(!IsId(client))throw new Exception("Enter the 32-character Client ID from Spotify.");
 id=client;string verifier=Rand(),challenge;state=Rand();
 using(var sha=SHA256.Create())challenge=Enc(sha.ComputeHash(utf.GetBytes(verifier)));
 var wait=reply=new TaskCompletionSource<string>();
 try{
 Process.Start("https://accounts.spotify.com/authorize?response_type=code&client_id="+id+"&redirect_uri="+Uri.EscapeDataString(callback)+"&scope=user-library-modify%20user-follow-modify&state="+state+"&code_challenge_method=S256&code_challenge="+challenge);
 if(await Task.WhenAny(wait.Task,Task.Delay(120000))!=wait.Task)throw new Exception("Sign-in expired. Try again.");
 var code=await wait.Task;
 if(String.IsNullOrEmpty(code))throw new Exception("Sign-in cancelled.");
 await Token(new Dictionary<string,string>{{"grant_type","authorization_code"},{"code",code},{"redirect_uri",callback},{"code_verifier",verifier}});
 }finally{reply=null;}
 }
 // Spotify sends the browser to wfuv-menubar://callback, which Windows hands to the app. See Links.cs.
 public void Return(Uri url){var q=HttpUtility.ParseQueryString(url.Query);if(reply!=null&&q["state"]==state)reply.TrySetResult(q["code"]);}
 async Task Token(Dictionary<string,string> p){
 p["client_id"]=id;
 using(var res=await http.PostAsync("https://accounts.spotify.com/api/token",new FormUrlEncodedContent(p))){
 if(!res.IsSuccessStatusCode)throw new Exception("Spotify sign-in failed. Check your Client ID and reconnect.");
 dynamic obj=new JavaScriptSerializer().DeserializeObject(await res.Content.ReadAsStringAsync());
 token=obj["access_token"];expiry=DateTime.UtcNow.AddSeconds((int)obj["expires_in"]-60);
 if(obj.ContainsKey("refresh_token"))refresh=obj["refresh_token"];
 Directory.CreateDirectory(Path.GetDirectoryName(file));
 File.WriteAllBytes(file,ProtectedData.Protect(utf.GetBytes(id+"|"+refresh),null,DataProtectionScope.CurrentUser));
 }}
 async Task<string> Call(HttpMethod method,string path){
 using(var req=new HttpRequestMessage(method,"https://api.spotify.com/v1/"+path)){
 req.Headers.Authorization=new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer",token);
 using(var res=await http.SendAsync(req)){
 if(!res.IsSuccessStatusCode)throw new Exception("Spotify returned "+(int)res.StatusCode+". Check app access or reconnect in Settings.");
 return await res.Content.ReadAsStringAsync();
 }}}
 static string Norm(string s){return Regex.Replace(s.ToLowerInvariant(),@"[^\p{L}\p{N}]","");}
 public async Task Save(string song,string artist,bool follow){
 if(token==null||DateTime.UtcNow>=expiry)await Token(new Dictionary<string,string>{{"grant_type","refresh_token"},{"refresh_token",refresh}});
 string type=follow?"artist":"track";
 dynamic result=new JavaScriptSerializer().DeserializeObject(await Call(HttpMethod.Get,"search?limit=10&type="+type+"&q="+Uri.EscapeDataString(follow?artist:song+" "+artist)));
 foreach(dynamic item in result[type+"s"]["items"]){
 if(item==null||Norm(item["name"])!=Norm(follow?artist:song))continue;
 if(!follow){bool match=false;foreach(dynamic a in item["artists"])if(Norm(a["name"])==Norm(artist))match=true;if(!match)continue;}
 await Call(HttpMethod.Put,"me/library?uris="+Uri.EscapeDataString(item["uri"]));return;
 }
 throw new Exception("No exact Spotify match. Use Spotify search to choose a version.");
 }
}
