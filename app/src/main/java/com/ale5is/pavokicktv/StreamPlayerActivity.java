package com.ale5is.pavokicktv;

import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import java.util.HashMap;
import java.util.Map;
import android.graphics.Color;
import android.media.AudioManager;
import android.os.Bundle;
import android.content.res.Configuration;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.PopupWindow;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

import com.google.android.exoplayer2.ExoPlayer;
import com.google.android.exoplayer2.MediaItem;
import com.google.android.exoplayer2.PlaybackException;
import com.google.android.exoplayer2.Player;
import com.google.android.exoplayer2.PlaybackParameters;
import com.google.android.exoplayer2.trackselection.DefaultTrackSelector;
import com.google.android.exoplayer2.ui.AspectRatioFrameLayout;
import com.google.android.exoplayer2.ui.PlayerView;
import com.google.android.exoplayer2.upstream.DefaultHttpDataSource;

public class StreamPlayerActivity extends Activity {
    public static final String EXTRA_CHANNEL = "channel";
    public static final String EXTRA_VOD_UUID = "vod_uuid";
    public static final String EXTRA_VOD_TITLE = "vod_title";
    public static final String EXTRA_MEDIA_URL = "media_url";
    public static final String EXTRA_MEDIA_KIND = "media_kind";
    private static final String STATE_MEDIA_URL = "player_media_url";
    private static final String STATE_POSITION = "player_position";
    private static final String STATE_PLAYING = "player_playing";
    private static final String PREFS = "pavokicktv";
    private static final String PREF_QUALITY = "playback_quality";
    private static final int MAX_LIVE_RECONNECT_ATTEMPTS = 3;

    private ExoPlayer player;
    private DefaultTrackSelector trackSelector;
    private PlayerView playerView;
    private TextView status;
    private LinearLayout topBar;
    private View controllerView;
    private SeekBar volumeSlider;
    private PopupWindow volumePopup;
    private View volumeButton;
    private final java.util.Set<View> highlightedViews=new java.util.HashSet<>();
    private final Handler playbackHandler=new Handler(Looper.getMainLooper());
    private boolean controlsHiddenByCenter;
    private int navigationZone=0;
    private View lastTopFocus;
    private int lastTopFocusIndex=0;
    private View lastPlaybackControl;
    private int lastPlaybackControlId=View.NO_ID;
    private boolean changingFocus;
    private String channel, vodUuid, vodTitle, directMediaUrl, mediaKind;
    private String currentMediaUrl;
    private boolean livePlayback;
    private boolean backgroundPipEnabled;
    private Button pipButton;
    private volatile boolean liveRecordingActive;
    private boolean liveRecordingInitialSeekPending;
    private boolean liveReconnectPending;
    private int liveReconnectAttempts;
    private int liveReconnectGeneration;
    private final Runnable liveBufferingWatchdog=()->{
        if(livePlayback && player!=null && player.getPlayWhenReady()
                && player.getPlaybackState()==Player.STATE_BUFFERING){
            reconnectLive();
        }
    };
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN,WindowManager.LayoutParams.FLAG_FULLSCREEN);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        // Keep the player's aspect ratio while allowing portrait phone layouts.
        channel=getIntent().getStringExtra(EXTRA_CHANNEL);
        vodUuid=getIntent().getStringExtra(EXTRA_VOD_UUID);
        vodTitle=getIntent().getStringExtra(EXTRA_VOD_TITLE);
        directMediaUrl=getIntent().getStringExtra(EXTRA_MEDIA_URL);
        mediaKind=getIntent().getStringExtra(EXTRA_MEDIA_KIND);
        livePlayback="live".equals(mediaKind) || (mediaKind==null
                && (vodUuid==null || vodUuid.trim().isEmpty())
                && (directMediaUrl==null || directMediaUrl.trim().isEmpty()));
        if(channel==null || channel.trim().length()==0){finish();return;}
        buildPlayerUi();
        String restoredUrl=state==null?null:state.getString(STATE_MEDIA_URL);
        if(!livePlayback && restoredUrl!=null && restoredUrl.startsWith("http")){
            playResolvedUrl(restoredUrl,state.getLong(STATE_POSITION,0L),state.getBoolean(STATE_PLAYING,true));
        }else{
            resolveAndPlay();
        }
    }

    @Override protected void onSaveInstanceState(Bundle out){
        if(player!=null && player.getCurrentMediaItem()!=null){
            String url=currentMediaUrl;
            if(url==null && player.getCurrentMediaItem().localConfiguration!=null)
                url=player.getCurrentMediaItem().localConfiguration.uri.toString();
            if(url!=null)out.putString(STATE_MEDIA_URL,url);
            out.putLong(STATE_POSITION,Math.max(0L,player.getCurrentPosition()));
            out.putBoolean(STATE_PLAYING,player.getPlayWhenReady() && player.getPlaybackState()!=Player.STATE_ENDED);
        }
        super.onSaveInstanceState(out);
    }

    @Override public void onConfigurationChanged(Configuration newConfig){
        super.onConfigurationChanged(newConfig);
        // PlayerView fills the resized content frame; keep the existing ExoPlayer instance.
    }

    private void buildPlayerUi() {
        FrameLayout frame=new FrameLayout(this);frame.setBackgroundColor(Color.BLACK);
        playerView=new PlayerView(this);playerView.setUseController(true);
        playerView.setControllerAutoShow(true);playerView.setControllerHideOnTouch(true);
        playerView.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        playerView.setShowBuffering(PlayerView.SHOW_BUFFERING_ALWAYS);
        frame.addView(playerView,new FrameLayout.LayoutParams(-1,-1));

 
        topBar=new LinearLayout(this);topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);topBar.setPadding(8,5,8,5);
        topBar.setBackgroundColor(0x99000000);
        Button back=button("VOLVER");back.setOnClickListener(v->finish());topBar.addView(back);
        TextView name=new TextView(this);
        name.setText(livePlayback?"  ● EN VIVO · "+channel:"  "+(vodTitle!=null?vodTitle:channel));
        name.setTextColor(Color.WHITE);name.setTextSize(14);
        name.setSingleLine(true);name.setEllipsize(android.text.TextUtils.TruncateAt.END);
        topBar.addView(name,new LinearLayout.LayoutParams(0,-2,1));
        Button quality=button("HD");quality.setContentDescription("Calidad de video");quality.setTextSize(12);quality.setOnClickListener(this::showQualityMenu);topBar.addView(quality);
        Button speed=button("1x");speed.setContentDescription("Velocidad de reproducción");speed.setTextSize(12);speed.setOnClickListener(this::showSpeedMenu);topBar.addView(speed);
        pipButton=button("");
        pipButton.setTextSize(12);
        pipButton.setContentDescription("Activar o desactivar ventana flotante al pulsar Inicio");
        pipButton.setCompoundDrawablesWithIntrinsicBounds(R.drawable.ic_picture_in_picture,0,0,0);
        pipButton.setMinWidth(dp(44));
        pipButton.setPadding(dp(10),0,dp(10),0);
        pipButton.setGravity(Gravity.CENTER);
        pipButton.setOnClickListener(v->toggleBackgroundPip());
        topBar.addView(pipButton);
        Button speaker=button("VOL");
        speaker.setTextSize(12);
        speaker.setContentDescription("Volumen");
        volumeButton=speaker;
        speaker.setOnClickListener(v->toggleVolumeSlider(speaker));
        topBar.addView(speaker);
        FrameLayout.LayoutParams topParams=new FrameLayout.LayoutParams(-1,-2,Gravity.TOP);frame.addView(topBar,topParams);

        status=new TextView(this);status.setText("Conectando con KICK...");
        status.setTextColor(Color.WHITE);status.setTextSize(16);status.setGravity(Gravity.CENTER);
        frame.addView(status,new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER));
        setContentView(frame);

        for(int i=0;i<topBar.getChildCount();i++){
            View child=topBar.getChildAt(i);
            if(child.isFocusable())addFocusHighlight(child);
        }
        int[] playbackControlIds = {
                com.google.android.exoplayer2.ui.R.id.exo_play,
                com.google.android.exoplayer2.ui.R.id.exo_pause,
                com.google.android.exoplayer2.ui.R.id.exo_ffwd,
                com.google.android.exoplayer2.ui.R.id.exo_rew,
                com.google.android.exoplayer2.ui.R.id.exo_prev,
                com.google.android.exoplayer2.ui.R.id.exo_next,
                com.google.android.exoplayer2.ui.R.id.exo_settings
        };
        for(int id:playbackControlIds){
            View control=playerView.findViewById(id);
            if(control!=null && control.isFocusable())addFocusHighlight(control);
        }
        playerView.setControllerVisibilityListener(visibility->{
            if(topBar!=null){
                boolean touchDevice=getPackageManager().hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN);
                if(touchDevice)
                    topBar.setVisibility(visibility==View.VISIBLE?View.VISIBLE:View.GONE);
                else
                    topBar.setVisibility(navigationZone==0?View.VISIBLE:View.INVISIBLE);
            }
        });

        trackSelector=new DefaultTrackSelector(this);
        applyQuality(getSharedPreferences(PREFS,MODE_PRIVATE).getInt(PREF_QUALITY,0),false);
        boolean kickArchiveMedia=(vodUuid!=null && !vodUuid.trim().isEmpty()) || "clip".equals(mediaKind);
        String mediaUserAgent=kickArchiveMedia
                ? KickVodResolver.VOD_USER_AGENT : KickStreamResolver.USER_AGENT;
        DefaultHttpDataSource.Factory dataSourceFactory=new DefaultHttpDataSource.Factory()
                .setUserAgent(mediaUserAgent).setConnectTimeoutMs(15000)
                .setReadTimeoutMs(20000).setAllowCrossProtocolRedirects(true);
        // The minted VOD manifest is served by Kick's web player. Keep these headers
        // scoped to VOD playback so the existing live and clips paths remain unchanged.
        if(kickArchiveMedia){
            Map<String,String> archiveHeaders=new HashMap<>();
            archiveHeaders.put("Accept","*/*");
            archiveHeaders.put("Origin","https://kick.com");
            archiveHeaders.put("Referer","clip".equals(mediaKind)
                    ? "https://kick.com/"+channel+"/clips" : "https://kick.com/");
            dataSourceFactory.setDefaultRequestProperties(archiveHeaders);
        }
        com.google.android.exoplayer2.upstream.DataSource.Factory liveAwareDataSourceFactory=
                new LiveRecordingDataSourceFactory(dataSourceFactory,()->liveRecordingActive);
        player=new ExoPlayer.Builder(this).setTrackSelector(trackSelector)
                .setMediaSourceFactory(new com.google.android.exoplayer2.source.DefaultMediaSourceFactory(liveAwareDataSourceFactory)).build();
        playerView.setPlayer(player);
        playerView.post(()->{
            controllerView=playerView.findViewById(com.google.android.exoplayer2.ui.R.id.exo_controller);
            View controller=controllerView;
            if(controller!=null && controller.getLayoutParams() instanceof FrameLayout.LayoutParams){
                FrameLayout.LayoutParams controllerParams=(FrameLayout.LayoutParams)controller.getLayoutParams();
                controllerParams.bottomMargin=dp(18);
                controller.setLayoutParams(controllerParams);
            }
            attachPlayerControlHighlights();
        });
        player.addListener(new Player.Listener(){
            @Override public void onPlaybackStateChanged(int state){
                if(state==Player.STATE_READY){
                    playbackHandler.removeCallbacks(liveBufferingWatchdog);
                    if(liveReconnectPending){
                        // The existing stream recovered before the refresh completed.
                        liveReconnectGeneration++;
                        liveReconnectPending=false;
                    }
                    liveReconnectAttempts=0;
                    if(liveRecordingInitialSeekPending){
                        liveRecordingInitialSeekPending=false;
                        player.seekToDefaultPosition();
                        player.setPlayWhenReady(true);
                    }
                    status.setVisibility(View.GONE);
                }
                if(state==Player.STATE_BUFFERING){
                    status.setText(livePlayback?"Conectando con el directo...":"Cargando video...");
                    status.setVisibility(View.VISIBLE);
                    if(livePlayback){
                        playbackHandler.removeCallbacks(liveBufferingWatchdog);
                        playbackHandler.postDelayed(liveBufferingWatchdog,20000L);
                    }
                }
                if(state==Player.STATE_ENDED){
                    if(livePlayback)reconnectLive();
                    else{status.setText("La reproducción terminó.");status.setVisibility(View.VISIBLE);}
                }
            }
            @Override public void onPlayerError(PlaybackException error){
                playbackHandler.removeCallbacks(liveBufferingWatchdog);
                if(livePlayback){
                    if(isDecoderFailure(error)){
                        status.setText("El dispositivo no puede decodificar esta calidad de video. Prueba otra calidad.");
                        status.setVisibility(View.VISIBLE);
                    }else{
                        reconnectLive();
                    }
                }else{
                    status.setText("No se pudo reproducir el contenido. KICK puede haber cambiado su API.");
                    status.setVisibility(View.VISIBLE);
                }
            }
        });
    }
    private boolean isDecoderFailure(PlaybackException error){
        return error.errorCode==PlaybackException.ERROR_CODE_DECODER_INIT_FAILED
                || error.errorCode==PlaybackException.ERROR_CODE_DECODER_QUERY_FAILED
                || error.errorCode==PlaybackException.ERROR_CODE_DECODING_FAILED
                || error.errorCode==PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES
                || error.errorCode==PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED;
    }
    private int dp(float value){return (int)(value*getResources().getDisplayMetrics().density+0.5f);}
    private void addFocusHighlight(View view){
        if(view==null || highlightedViews.contains(view))return;
        highlightedViews.add(view);
        final android.graphics.drawable.Drawable original=view.getBackground();
        view.setOnFocusChangeListener((v,focused)->{
            if(focused){
                if(!changingFocus){
                    if(v.getParent()==topBar || isDescendantOf(v,topBar)){
                        navigationZone=0;
                        lastTopFocus=v;
                        lastTopFocusIndex=topBar.indexOfChild(v);
                    }else if(v.getId()==com.google.android.exoplayer2.ui.R.id.exo_progress){
                        navigationZone=3;
                    }else if(isDescendantOf(v,playerView)){
                        navigationZone=2;
                        lastPlaybackControl=v;
                        lastPlaybackControlId=v.getId();
                    }
                    controlsHiddenByCenter=false;
                }
                if(topBar!=null)topBar.setVisibility(navigationZone==0?View.VISIBLE:View.GONE);
                if(v.getId()==com.google.android.exoplayer2.ui.R.id.exo_progress){
                    v.setBackground(original);
                    v.setScaleX(1f);v.setScaleY(1f);
                }else{
                    android.graphics.drawable.GradientDrawable outline=new android.graphics.drawable.GradientDrawable();
                    outline.setColor(0x6633B5E5);outline.setCornerRadius(dp(6));
                    outline.setStroke(dp(3),0xFFFFFFFF);v.setBackground(outline);
                    v.setScaleX(1.04f);v.setScaleY(1.04f);
                }
            }else{
                v.setBackground(original);v.setScaleX(1f);v.setScaleY(1f);
            }
        });
    }
    private boolean isDescendantOf(View child,ViewGroup parent){
        android.view.ViewParent p=child.getParent();
        while(p!=null){if(p==parent)return true;if(!(p instanceof android.view.View))break;p=((android.view.View)p).getParent();}
        return false;
    }
    private void attachPlayerControlHighlights(){
        int[] ids={com.google.android.exoplayer2.ui.R.id.exo_play,com.google.android.exoplayer2.ui.R.id.exo_pause,
                com.google.android.exoplayer2.ui.R.id.exo_ffwd,com.google.android.exoplayer2.ui.R.id.exo_rew,
                com.google.android.exoplayer2.ui.R.id.exo_prev,com.google.android.exoplayer2.ui.R.id.exo_next,
                com.google.android.exoplayer2.ui.R.id.exo_settings,com.google.android.exoplayer2.ui.R.id.exo_progress};
        for(int id:ids){View v=playerView.findViewById(id);if(v!=null)addFocusHighlight(v);}
    }
    private Button button(String label){Button b=new Button(this);b.setText(label);b.setTextSize(11);b.setFocusable(true);return b;}

    private void toggleBackgroundPip(){
        if(android.os.Build.VERSION.SDK_INT<26){
            Toast.makeText(this,"La ventana flotante requiere Android 8.0 o superior. En Android 5.1 no existe PiP nativo.",Toast.LENGTH_LONG).show();
            return;
        }
        backgroundPipEnabled=!backgroundPipEnabled;
        pipButton.setSelected(backgroundPipEnabled);
        pipButton.setContentDescription(backgroundPipEnabled
                ?"Desactivar ventana flotante":"Activar ventana flotante al pulsar Inicio");
        Toast.makeText(this,backgroundPipEnabled
                ?"Ventana flotante activada. Pulsa Inicio para minimizar el reproductor."
                :"Ventana flotante desactivada.",Toast.LENGTH_SHORT).show();
    }

    @Override public void onUserLeaveHint(){
        super.onUserLeaveHint();
        if(backgroundPipEnabled && android.os.Build.VERSION.SDK_INT>=26
                && player!=null && player.getCurrentMediaItem()!=null){
            try{
                android.app.PictureInPictureParams params=new android.app.PictureInPictureParams.Builder()
                        .setAspectRatio(new android.util.Rational(16,9)).build();
                enterPictureInPictureMode(params);
            }catch(IllegalStateException ignored){
                // If the system refuses PiP, keep normal Activity lifecycle behavior.
            }
        }
    }

    @Override public void onPictureInPictureModeChanged(boolean inPipMode,Configuration newConfig){
        super.onPictureInPictureModeChanged(inPipMode,newConfig);
        if(inPipMode){
            if(topBar!=null)topBar.setVisibility(View.GONE);
            if(playerView!=null)playerView.hideController();
        }else if(topBar!=null){
            topBar.setVisibility(View.VISIBLE);
        }
    }

    private void hideHud(){
        View focused=getCurrentFocus();
        if(focused!=null){
            if(focused==topBar || isDescendantOf(focused,topBar)){
                lastTopFocus=focused;
                lastTopFocusIndex=topBar.indexOfChild(focused);
            }else if(focused.getId()==com.google.android.exoplayer2.ui.R.id.exo_progress){
                navigationZone=3;
            }else if(isDescendantOf(focused,playerView)){
                lastPlaybackControl=focused;
                lastPlaybackControlId=focused.getId();
            }
        }
        controlsHiddenByCenter=true;
        navigationZone=1;
        if(topBar!=null)topBar.setVisibility(View.INVISIBLE);
        if(playerView!=null)playerView.hideController();
    }

    private void showTopZone(){
        controlsHiddenByCenter=false;
        navigationZone=0;
        if(topBar!=null)topBar.setVisibility(View.VISIBLE);
        if(playerView!=null)playerView.hideController();
        if(topBar!=null)topBar.post(()->{
            View target=lastTopFocusIndex>=0 && lastTopFocusIndex<topBar.getChildCount()
                    ?topBar.getChildAt(lastTopFocusIndex):null;
            if(target==null || !target.isFocusable() || target.getVisibility()!=View.VISIBLE){
                target=topBar.getChildAt(0);
            }
            if(target!=null && target.isFocusable()){
                changingFocus=true;
                boolean focused=target.requestFocus();
                changingFocus=false;
                if(!focused){
                    for(int i=0;i<topBar.getChildCount();i++){
                        View candidate=topBar.getChildAt(i);
                        if(candidate.isFocusable() && candidate.getVisibility()==View.VISIBLE
                                && candidate.requestFocus()){
                            target=candidate;
                            focused=true;
                            break;
                        }
                    }
                }
                if(focused){
                    lastTopFocus=target;
                    lastTopFocusIndex=topBar.indexOfChild(target);
                }
            }
        });
    }

    private void showBottomZone(){
        controlsHiddenByCenter=false;
        navigationZone=2;
        if(topBar!=null)topBar.setVisibility(View.INVISIBLE);
        if(playerView!=null){
            playerView.showController();
            playerView.post(()->{
                View target=lastPlaybackControlId!=View.NO_ID
                        ?playerView.findViewById(lastPlaybackControlId):lastPlaybackControl;
                if(target==null || !target.isFocusable() || target.getVisibility()!=View.VISIBLE){
                    target=playerView.findViewById(player!=null && player.isPlaying()
                            ?com.google.android.exoplayer2.ui.R.id.exo_pause
                            :com.google.android.exoplayer2.ui.R.id.exo_play);
                }
                if(target==null || !target.isFocusable() || target.getVisibility()!=View.VISIBLE)
                    target=playerView.findViewById(com.google.android.exoplayer2.ui.R.id.exo_play);
                if(target!=null){
                    changingFocus=true;
                    target.requestFocus();
                    changingFocus=false;
                    lastPlaybackControl=target;
                    lastPlaybackControlId=target.getId();
                }
            });
        }
    }

    private void resolveAndPlay(){
        if(directMediaUrl!=null && directMediaUrl.startsWith("http")){playResolvedUrl(directMediaUrl);return;}
        if(vodUuid!=null && vodUuid.length()>0){
            status.setText("Preparando video anterior...");
            KickVodResolver.resolvePlayback(vodUuid,getIntent().getStringExtra("vod_source"),new KickVodResolver.PlaybackCallback(){
                @Override public void onSuccess(String url){runOnUiThread(()->playResolvedUrl(url));}
                @Override public void onError(String message){runOnUiThread(()->showPlaybackError(message));}
            });return;
        }
        if(livePlayback){
            status.setText("Buscando la grabación completa del directo...");
            status.setVisibility(View.VISIBLE);
            KickVodResolver.resolveLiveRecording(channel,new KickVodResolver.LiveRecordingCallback(){
                @Override public void onSuccess(String url){
                    runOnUiThread(()->startLiveRecordingPlayback(url));
                }
                @Override public void onError(String message){runOnUiThread(()->resolveLiveEdge());}
            });
            return;
        }
        resolveLiveEdge();
    }

    private void resolveLiveEdge(){
        KickStreamResolver.resolve(channel,new KickStreamResolver.Callback(){
            @Override public void onSuccess(String url){runOnUiThread(()->playResolvedUrl(url));}
            @Override public void onError(String message){runOnUiThread(()->{
                if(livePlayback)reconnectLive();
                else showPlaybackError(message);
            });}
        });
    }

    private void startLiveRecordingPlayback(String url){
        if(isFinishing()||player==null)return;
        liveRecordingActive=true;
        liveRecordingInitialSeekPending=true;
        currentMediaUrl=url;
        MediaItem media=new MediaItem.Builder().setUri(url)
                .setMimeType(com.google.android.exoplayer2.util.MimeTypes.APPLICATION_M3U8).build();
        player.setPlayWhenReady(false);
        player.setMediaItem(media);
        player.prepare();
        status.setText("Cargando la línea de tiempo completa del directo...");
        status.setVisibility(View.VISIBLE);
    }

    private void playResolvedUrl(String url){playResolvedUrl(url,0L,true);}

    private void playResolvedUrl(String url,long positionMs,boolean playWhenReady){
        if(isFinishing()||player==null)return;
        liveRecordingActive=false;
        liveRecordingInitialSeekPending=false;
        currentMediaUrl=url;
        String lower=url.toLowerCase(java.util.Locale.ROOT);
        String path=lower.split("\\?",2)[0];
        MediaItem.Builder media=new MediaItem.Builder().setUri(url);
        if(path.endsWith(".m3u8"))
            media.setMimeType(com.google.android.exoplayer2.util.MimeTypes.APPLICATION_M3U8);
        else if(path.endsWith(".mp4") || "clip".equals(mediaKind))
            media.setMimeType(com.google.android.exoplayer2.util.MimeTypes.VIDEO_MP4);
        player.setMediaItem(media.build());
        player.prepare();
        if(livePlayback){
            // Always start/restart a live channel at the newest available point.
            // Never restore a previous DVR offset for live streams.
            player.seekToDefaultPosition();
        }else if(positionMs>0){
            player.seekTo(positionMs);
        }
        player.setPlayWhenReady(playWhenReady);
        status.setText("Iniciando reproducción...");status.setVisibility(View.VISIBLE);
    }
    private void reconnectLive(){
        if(!livePlayback || isFinishing() || player==null
                || (player.getCurrentMediaItem()!=null && !player.getPlayWhenReady())
                || liveReconnectPending)return;
        if(liveReconnectAttempts>=MAX_LIVE_RECONNECT_ATTEMPTS){
            status.setText("No se pudo recuperar el directo. Comprueba la conexión e inténtalo de nuevo.");
            status.setVisibility(View.VISIBLE);
            return;
        }
        liveRecordingActive=false;
        final int attempt=++liveReconnectAttempts;
        final int generation=++liveReconnectGeneration;
        final long delayMs=attempt==1?750L:(attempt==2?2000L:5000L);
        liveReconnectPending=true;
        status.setText("El directo se interrumpió. Reconectando... ("+attempt+"/"+MAX_LIVE_RECONNECT_ATTEMPTS+")");
        status.setVisibility(View.VISIBLE);
        playbackHandler.postDelayed(()->{
            if(generation!=liveReconnectGeneration || isFinishing() || player==null){
                if(generation==liveReconnectGeneration)liveReconnectPending=false;
                return;
            }
            KickStreamResolver.resolve(channel,new KickStreamResolver.Callback(){
                @Override public void onSuccess(String url){runOnUiThread(()->{
                    if(generation!=liveReconnectGeneration || isFinishing() || player==null){
                        if(generation==liveReconnectGeneration)liveReconnectPending=false;
                        return;
                    }
                    liveReconnectPending=false;
                    // playResolvedUrl seeks to the newest live edge after URL refresh.
                    playResolvedUrl(url);
                });}
                @Override public void onError(String message){runOnUiThread(()->{
                    if(generation!=liveReconnectGeneration)return;
                    liveReconnectPending=false;
                    if(liveReconnectAttempts<MAX_LIVE_RECONNECT_ATTEMPTS)reconnectLive();
                    else showPlaybackError("No se pudo reconectar con KICK: "+message);
                });}
            });
        },delayMs);
    }
    private void showPlaybackError(String message){
        if(isFinishing())return;status.setText(message);status.setVisibility(View.VISIBLE);
        Toast.makeText(this,message,Toast.LENGTH_LONG).show();
    }
    private void showQualityMenu(View anchor){
        PopupMenu menu=new PopupMenu(this,anchor);
        menu.getMenu().add(0,0,0,"Automática");
        menu.getMenu().add(0,1080,1,"Hasta 1080p");
        menu.getMenu().add(0,720,2,"Hasta 720p");
        menu.getMenu().add(0,480,3,"Hasta 480p");
        menu.getMenu().add(0,360,4,"Hasta 360p");
        menu.setOnMenuItemClickListener(item->{applyQuality(item.getItemId(),true);return true;});menu.show();
    }
    private void applyQuality(int height,boolean save){
        if(trackSelector==null)return;
        DefaultTrackSelector.Parameters.Builder p=trackSelector.buildUponParameters();
        if(height==0)p.setMaxVideoSize(Integer.MAX_VALUE,Integer.MAX_VALUE);
        else p.setMaxVideoSize(Integer.MAX_VALUE,height);
        trackSelector.setParameters(p);
        if(save)getSharedPreferences(PREFS,MODE_PRIVATE).edit().putInt(PREF_QUALITY,height).apply();
        String label=height==0?"Automática":"Hasta "+height+"p";
        if(save)Toast.makeText(this,"Calidad guardada: "+label,Toast.LENGTH_SHORT).show();
    }
    private void showSpeedMenu(View anchor){
        PopupMenu menu=new PopupMenu(this,anchor);
        menu.getMenu().add(0,50,0,"0,5×");menu.getMenu().add(0,75,1,"0,75×");
        menu.getMenu().add(0,100,2,"1× Normal");menu.getMenu().add(0,125,3,"1,25×");
        menu.getMenu().add(0,150,4,"1,5×");menu.getMenu().add(0,200,5,"2×");
        menu.setOnMenuItemClickListener(item->{
            if(player!=null){float rate=item.getItemId()/100f;player.setPlaybackParameters(new PlaybackParameters(rate));
                Toast.makeText(this,"Velocidad: "+item.getTitle(),Toast.LENGTH_SHORT).show();}
            return true;
        });menu.show();
    }
    private void toggleVolumeSlider(View anchor){
        if(volumePopup!=null && volumePopup.isShowing()){
            volumePopup.dismiss();
            return;
        }
        LinearLayout panel=new LinearLayout(this);
        panel.setOrientation(LinearLayout.HORIZONTAL);
        panel.setGravity(Gravity.CENTER_VERTICAL);
        panel.setPadding(dp(12),dp(8),dp(12),dp(8));
        panel.setBackgroundColor(0xEE202020);
        TextView icon=new TextView(this);
        icon.setText("VOL");icon.setTextColor(Color.WHITE);icon.setTextSize(11);
        icon.setGravity(Gravity.CENTER);
        panel.addView(icon,new LinearLayout.LayoutParams(dp(36),dp(48)));
        volumeSlider=new SeekBar(this);
        AudioManager audio=(AudioManager)getSystemService(Context.AUDIO_SERVICE);
        int maxVolume=audio==null?15:audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        volumeSlider.setMax(Math.max(1,maxVolume));
        volumeSlider.setPadding(dp(8),0,dp(8),0);
        volumeSlider.setThumbOffset(dp(12));
        if(audio!=null)volumeSlider.setProgress(audio.getStreamVolume(AudioManager.STREAM_MUSIC));
        volumeSlider.setFocusable(true);
        volumeSlider.setContentDescription("Nivel de volumen");
        volumeSlider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            @Override public void onProgressChanged(SeekBar seekBar,int progress,boolean fromUser){
                if(fromUser){
                    AudioManager manager=(AudioManager)getSystemService(Context.AUDIO_SERVICE);
                    if(manager!=null){
                        manager.setStreamVolume(AudioManager.STREAM_MUSIC,progress,0);
                    }
                }
            }
            @Override public void onStartTrackingTouch(SeekBar seekBar){}
            @Override public void onStopTrackingTouch(SeekBar seekBar){}
        });
        FrameLayout sliderContainer=new FrameLayout(this);
        panel.addView(sliderContainer,new LinearLayout.LayoutParams(dp(180),dp(48)));
        FrameLayout.LayoutParams sliderLayout=new FrameLayout.LayoutParams(-1,dp(40),Gravity.CENTER_VERTICAL);
        sliderLayout.topMargin=dp(4);
        sliderContainer.addView(volumeSlider,sliderLayout);
        volumePopup=new PopupWindow(panel,dp(250),dp(64),true);
        volumePopup.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(0xEE202020));
        volumePopup.setOutsideTouchable(true);
        volumePopup.setOnDismissListener(()->{
            volumePopup=null;
            if(volumeButton!=null && navigationZone==0)volumeButton.requestFocus();
        });
        volumePopup.showAsDropDown(anchor,0,dp(4));
        volumeSlider.requestFocus();
    }
    private void changeVolume(boolean up){
        AudioManager audio=(AudioManager)getSystemService(Context.AUDIO_SERVICE);
        if(audio!=null)audio.adjustStreamVolume(AudioManager.STREAM_MUSIC,
                up?AudioManager.ADJUST_RAISE:AudioManager.ADJUST_LOWER,AudioManager.FLAG_SHOW_UI);
    }
    @Override public boolean dispatchKeyEvent(KeyEvent event){
        int key=event.getKeyCode();
        if(event.getAction()==KeyEvent.ACTION_DOWN){
            if(key==KeyEvent.KEYCODE_VOLUME_UP || key==KeyEvent.KEYCODE_VOLUME_DOWN)
                return super.dispatchKeyEvent(event);

            if(key==KeyEvent.KEYCODE_DPAD_UP){
                if(navigationZone==3){
                    View progress=playerView==null?null:
                            playerView.findViewById(com.google.android.exoplayer2.ui.R.id.exo_progress);
                    if(progress!=null && progress.isFocusable() && progress.getVisibility()==View.VISIBLE){
                        View target=lastPlaybackControlId!=View.NO_ID
                                ?playerView.findViewById(lastPlaybackControlId):lastPlaybackControl;
                        if(target==null || !target.isFocusable() || target.getVisibility()!=View.VISIBLE){
                            target=playerView.findViewById(player!=null && player.isPlaying()
                                    ?com.google.android.exoplayer2.ui.R.id.exo_pause
                                    :com.google.android.exoplayer2.ui.R.id.exo_play);
                        }
                        if(target!=null && target.isFocusable() && target.getVisibility()==View.VISIBLE){
                            changingFocus=true;
                            boolean focused=target.requestFocus();
                            changingFocus=false;
                            if(focused){
                                navigationZone=2;
                                lastPlaybackControl=target;
                                lastPlaybackControlId=target.getId();
                                return true;
                            }
                        }
                        showBottomZone();
                        return true;
                    }
                    showBottomZone();
                    return true;
                }
                if(navigationZone==2){
                    hideHud();
                    return true;
                }
                if(navigationZone==1){
                    showTopZone();
                    return true;
                }
            }

            if(key==KeyEvent.KEYCODE_DPAD_DOWN){
                if(navigationZone==0){
                    hideHud();
                    return true;
                }
                if(navigationZone==1){
                    showBottomZone();
                    return true;
                }
                if(navigationZone==2){
                    View progress=playerView==null?null:
                            playerView.findViewById(com.google.android.exoplayer2.ui.R.id.exo_progress);
                    if(progress!=null && progress.isFocusable() && progress.getVisibility()==View.VISIBLE){
                        changingFocus=true;
                        progress.requestFocus();
                        changingFocus=false;
                        navigationZone=3;
                        return true;
                    }
                    return true;
                }
                if(navigationZone==3){
                    return true;
                }
            }

            if(navigationZone==1 && (key==KeyEvent.KEYCODE_DPAD_CENTER || key==KeyEvent.KEYCODE_ENTER
                    || key==KeyEvent.KEYCODE_DPAD_LEFT || key==KeyEvent.KEYCODE_DPAD_RIGHT))
                return true;
        }
        return super.dispatchKeyEvent(event);
    }
    @Override public void onBackPressed(){finish();}
    @Override protected void onStop(){
        super.onStop();
        if(player!=null && !(android.os.Build.VERSION.SDK_INT>=26 && isInPictureInPictureMode()))player.pause();
    }
    @Override protected void onDestroy(){
        liveReconnectGeneration++;
        playbackHandler.removeCallbacksAndMessages(null);
        if(playerView!=null)playerView.setPlayer(null);
        if(player!=null){player.release();player=null;}super.onDestroy();
    }
}
