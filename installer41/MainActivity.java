package com.dominoflashcoin.app;
import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.webkit.*;
import android.widget.*;
import android.view.*;
import com.getcapacitor.BridgeActivity;
import androidx.core.content.FileProvider;
import java.io.*;
import java.net.*;
import java.security.*;
import org.json.JSONObject;

public class MainActivity extends BridgeActivity {
 private static final String BASE="https://cakon170812-hub.github.io/marketflsh/android-stable/";
 private static final String APK="application/vnd.android.package-archive";
 private static final int CREATE=4180,ALLOW=4181;
 private AlertDialog dialog;
 private TextView status;
 private Button save,install;
 private ProgressBar progress;
 private File ready;
 private volatile boolean cancelled;
 private boolean busy;
 @Override public void onCreate(Bundle b){
  super.onCreate(b);
  getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
  if(getBridge()!=null && getBridge().getWebView()!=null){
   final WebView w=getBridge().getWebView();
   w.addJavascriptInterface(new Object(){
    @JavascriptInterface public void showUpdater(){
     runOnUiThread(()->{
      String u=w.getUrl();
      if(u!=null && u.startsWith("https://localhost/") && hasWindowFocus())panel();
     });
    }
   },"DfcAndroid41");
  }
 }
 private void panel(){
  File[] stale=getCacheDir().listFiles(); if(stale!=null)for(File x:stale)if(x.getName().startsWith("dfc-update-")&&x.getName().endsWith(".apk")&&System.currentTimeMillis()-x.lastModified()>86400000L)x.delete();
  if(isFinishing()||isDestroyed()||busy||(dialog!=null&&dialog.isShowing()))return;
  LinearLayout l=new LinearLayout(this);l.setOrientation(LinearLayout.VERTICAL);
  int pad=(int)(20*getResources().getDisplayMetrics().density);
  l.setPadding(pad,pad/2,pad,0);
  status=new TextView(this);status.setText("Elige una carpeta del teléfono o la tarjeta SD. Después podrás instalar la actualización.");
  progress=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);
  save=new Button(this);save.setText("Elegir carpeta y descargar");
  install=new Button(this);install.setText("Instalar");install.setVisibility(View.GONE);
  l.addView(status);l.addView(progress);l.addView(save);l.addView(install);
  ScrollView scroll=new ScrollView(this);scroll.addView(l);
  dialog=new AlertDialog.Builder(this).setTitle("Actualizar Dominó Flash Coin").setView(scroll).setNegativeButton("Cerrar",null).create();
  dialog.setOnDismissListener(d->cancelled=true);
  save.setOnClickListener(v->{
   Intent i=new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(APK).putExtra(Intent.EXTRA_TITLE,"Domino-Flash-Coin.apk");
   try{startActivityForResult(i,CREATE);}catch(Exception e){status.setText("No se pudo abrir el selector de archivos.");}
  });
  install.setOnClickListener(v->requestInstall());
  cancelled=false;dialog.show();
 }
 @Override protected void onActivityResult(int request,int result,Intent data){
  if(request==CREATE){
   if(dialog==null||!dialog.isShowing())return;
   if(result!=RESULT_OK||data==null||data.getData()==null){status.setText("Guardado cancelado.");return;}
   Uri dest=data.getData();
   if(!"content".equals(dest.getScheme())||dest.getAuthority()==null||dest.getAuthority().startsWith(getPackageName())){status.setText("Elige otra carpeta.");return;}
   save.setEnabled(false);install.setVisibility(View.GONE);progress.setProgress(0);ready=null;busy=true;
   status.setText("Descargando la versión oficial…");
   new Thread(()->download(dest)).start();return;
  }
  if(request==ALLOW){
   if(dialog!=null&&dialog.isShowing()){
    if(Build.VERSION.SDK_INT>=26&&getPackageManager().canRequestPackageInstalls())requestInstall();
    else status.setText("Permiso pendiente. Puedes volver a tocar Instalar.");
   }
   return;
  }
  super.onActivityResult(request,result,data);
 }
 private byte[] read(String path,int limit)throws Exception{
  HttpURLConnection c=(HttpURLConnection)new URL(BASE+path).openConnection();
  c.setConnectTimeout(15000);c.setReadTimeout(25000);c.setInstanceFollowRedirects(false);c.setUseCaches(false);
  try{
   if(c.getResponseCode()!=200)throw new IOException();
   try(InputStream in=c.getInputStream()){
    ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] buf=new byte[32768];int n;
    while((n=in.read(buf))!=-1){if(cancelled||out.size()+n>limit)throw new IOException();out.write(buf,0,n);}
    return out.toByteArray();
   }
  }finally{c.disconnect();}
 }
 private void download(Uri dest){
  File f=null;
  try{
   JSONObject m=new JSONObject(new String(read("info.json",4096),"UTF-8"));
   int size=m.getInt("size"),parts=m.getInt("parts");
   String hash=m.getString("sha256");
   if(size<1000000||size>60000000||parts!=(size+749999)/750000||!hash.matches("[a-f0-9]{64}"))throw new IOException();
   MessageDigest md=MessageDigest.getInstance("SHA-256");
   f=File.createTempFile("dfc-update-", ".apk",getCacheDir());
   try(FileOutputStream out=new FileOutputStream(f)){
    for(int i=0;i<parts;i++){
     if(cancelled)throw new IOException();
     byte[] bytes=read(i+".bin",750000);
     if(bytes.length!=Math.min(750000,size-i*750000))throw new IOException();
     out.write(bytes);md.update(bytes);
     final int pct=(i+1)*95/parts;runOnUiThread(()->progress.setProgress(pct));
    }
   }
   StringBuilder hex=new StringBuilder();for(byte b:md.digest())hex.append(String.format(java.util.Locale.ROOT,"%02x",b&255));
   if(!hash.equals(hex.toString()))throw new IOException();
   PackageManager pm=getPackageManager();
   PackageInfo current=pm.getPackageInfo(getPackageName(),PackageManager.GET_SIGNATURES);
   PackageInfo next=pm.getPackageArchiveInfo(f.getPath(),PackageManager.GET_SIGNATURES);
   if(next==null||!getPackageName().equals(next.packageName)||next.versionCode<current.versionCode||current.signatures==null||current.signatures.length!=1||!java.util.Arrays.equals(current.signatures,next.signatures))throw new IOException();
   if(cancelled)throw new IOException();
   try(InputStream in=new FileInputStream(f);OutputStream out=getContentResolver().openOutputStream(dest,"wt")){
    if(out==null)throw new IOException();byte[] buf=new byte[65536];int n;
    while((n=in.read(buf))!=-1)out.write(buf,0,n);
   }
   final File verified=f;
   runOnUiThread(()->{busy=false;if(cancelled){verified.delete();return;}ready=verified;progress.setProgress(100);
    status.setText("APK guardada y verificada. Confirma la instalación en Android.");
    save.setVisibility(View.GONE);install.setVisibility(View.VISIBLE);});
  }catch(Exception e){
   if(f!=null)f.delete();
   runOnUiThread(()->{busy=false;if(!cancelled){save.setEnabled(true);status.setText("No se completó la verificación o el guardado. Comprueba la conexión y el espacio disponible.");}});
  }
 }
 private void requestInstall(){
  try{
   if(ready==null||!ready.isFile())throw new IOException();
   if(Build.VERSION.SDK_INT>=26&&!getPackageManager().canRequestPackageInstalls()){
    status.setText("Autoriza a Dominó Flash Coin a instalar aplicaciones y regresa aquí.");
    startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:"+getPackageName())),ALLOW);return;
   }
   Uri uri=FileProvider.getUriForFile(this,getPackageName()+".fileprovider",ready);
   startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(uri,APK).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
  }catch(Exception e){status.setText("No se pudo abrir el instalador. Abre la APK guardada desde Archivos.");}
 }
 @Override public void onDestroy(){cancelled=true;if(dialog!=null)dialog.dismiss();super.onDestroy();}
}
