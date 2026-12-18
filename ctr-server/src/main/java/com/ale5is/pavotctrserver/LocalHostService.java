package com.ale5is.pavotctrserver;
import android.app.*;import android.content.*;import android.os.*;
public class LocalHostService extends Service{
 public static final String ACTION_START="com.ale5is.pavotctrserver.START",ACTION_STOP="com.ale5is.pavotctrserver.STOP",EXTRA_PORT="port",EXTRA_IDLE_MINUTES="idle_minutes",PREFS="pavo_ctr_server",KEY_RUNNING="running",KEY_STATUS="status";
 private static final String CHANNEL="pavo_ctr_server";private Thread worker;private PowerManager.WakeLock lock;
 @Override public void onCreate(){super.onCreate();if(Build.VERSION.SDK_INT>=26){NotificationChannel ch=new NotificationChannel(CHANNEL,"Pavo CTR Server",NotificationManager.IMPORTANCE_LOW);NotificationManager nm=getSystemService(NotificationManager.class);if(nm!=null)nm.createNotificationChannel(ch);}}
 @Override public int onStartCommand(Intent i,int f,int id){
  if(i!=null&&ACTION_STOP.equals(i.getAction())){NativeServer.requestStop();getSharedPreferences(PREFS,0).edit().putString(KEY_STATUS,"Deteniendo…").apply();return START_NOT_STICKY;}if(worker!=null&&worker.isAlive())return START_NOT_STICKY;
  int port=i==null?64001:i.getIntExtra(EXTRA_PORT,64001),mins=i==null?10:i.getIntExtra(EXTRA_IDLE_MINUTES,10);mins=Math.max(1,Math.min(60,mins));
  startForeground(64001,makeNotification());try{PowerManager pm=(PowerManager)getSystemService(POWER_SERVICE);if(pm!=null){lock=pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"PavoCTR:LocalServer");lock.setReferenceCounted(false);lock.acquire();}}catch(Exception ignored){}
  final int p=port,t=mins*60;getSharedPreferences(PREFS,0).edit().putBoolean(KEY_RUNNING,true).putString(KEY_STATUS,"Iniciando").apply();
  NativeServer.prepareStart();worker=new Thread(()->{int r=NativeServer.runServer(p,t);getSharedPreferences(PREFS,0).edit().putBoolean(KEY_RUNNING,false).putString(KEY_STATUS,r==0?"Apagado":"Error al iniciar ("+r+")").apply();stopSelf();},"PavoGasmoxServer");worker.start();return START_NOT_STICKY;
 }
 private Notification makeNotification(){int fl=PendingIntent.FLAG_UPDATE_CURRENT;if(Build.VERSION.SDK_INT>=23)fl|=PendingIntent.FLAG_IMMUTABLE;PendingIntent open=PendingIntent.getActivity(this,1,new Intent(this,MainActivity.class),fl);Intent si=new Intent(this,LocalHostService.class);si.setAction(ACTION_STOP);PendingIntent stop=PendingIntent.getService(this,2,si,fl);Notification.Builder b=Build.VERSION.SDK_INT>=26?new Notification.Builder(this,CHANNEL):new Notification.Builder(this);return b.setContentTitle("Pavo CTR Server").setContentText("Host local activo").setSmallIcon(android.R.drawable.stat_notify_sync).setContentIntent(open).setOngoing(true).addAction(android.R.drawable.ic_media_pause,"Detener",stop).build();}
 @Override public void onDestroy(){NativeServer.requestStop();if(lock!=null&&lock.isHeld())try{lock.release();}catch(Exception ignored){}super.onDestroy();}
 @Override public IBinder onBind(Intent i){return null;}
}