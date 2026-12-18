package com.ale5is.pavokicktv;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.ArrayList;
import java.util.List;

public class ChannelClipsActivity extends Activity {
    private static final String STATE_SORT = "clips_sort";
    private static final String STATE_RANGE = "clips_range";
    private static final String STATE_SCROLL = "clips_scroll";
    private LinearLayout root, list;
    private ScrollView scroll;
    private Button sortButton, rangeButton, loadMoreButton;
    private String channel;
    private String sort = "views";
    private String range = "week";
    private List<KickClipsResolver.Clip> clips = new ArrayList<>();
    private boolean loadingClips;
    private boolean loadingMore;
    private String loadError;
    private int restoreScrollY;
    private final Handler filterHandler=new Handler(Looper.getMainLooper());
    private Runnable pendingFilterLoad;
    private long loadGeneration=0;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN,WindowManager.LayoutParams.FLAG_FULLSCREEN);
        channel=getIntent().getStringExtra(ChannelHistoryActivity.EXTRA_CHANNEL);
        if(channel==null || channel.trim().length()==0){finish();return;}
        if(state!=null){
            sort=state.getString(STATE_SORT,"views");
            range=state.getString(STATE_RANGE,"week");
            restoreScrollY=state.getInt(STATE_SCROLL,0);
        }
        buildUi();
        if(clips.isEmpty()) load();
    }

    @Override public void onSaveInstanceState(Bundle out) {
        if(scroll!=null)restoreScrollY=scroll.getScrollY();
        out.putString(STATE_SORT,sort);
        out.putString(STATE_RANGE,range);
        out.putInt(STATE_SCROLL,restoreScrollY);
        super.onSaveInstanceState(out);
    }

    @Override public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        if(scroll!=null)restoreScrollY=scroll.getScrollY();
        buildUi();
        if(!clips.isEmpty())renderClips();
        else if(loadError!=null)renderError(loadError);
        else if(loadingClips)renderLoading();
        else load();
    }

    private int dp(float v){return (int)(v*getResources().getDisplayMetrics().density+0.5f);}
    private boolean isPortrait(){return getResources().getConfiguration().orientation==Configuration.ORIENTATION_PORTRAIT;}
    private boolean hasTouch(){return getPackageManager().hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN);}

    private TextView text(String value,int size,boolean bold){
        TextView t=new TextView(this);t.setText(value);t.setTextColor(Color.WHITE);t.setTextSize(size);
        if(bold)t.setTypeface(android.graphics.Typeface.DEFAULT,android.graphics.Typeface.BOLD);
        return t;
    }

    private void addButtonFocus(Button button) {
        button.setFocusable(true);
        button.setFocusableInTouchMode(!hasTouch());
        final android.graphics.drawable.Drawable normalBackground=button.getBackground();
        button.setOnFocusChangeListener((view,focused)->{
            if(focused){
                android.graphics.drawable.GradientDrawable selected=new android.graphics.drawable.GradientDrawable();
                selected.setColor(0xFF263D50);selected.setCornerRadius(dp(6));
                selected.setStroke(dp(3),0xFF42B8F4);view.setBackground(selected);
                view.setScaleX(1.03f);view.setScaleY(1.03f);
            }else{
                view.setBackground(normalBackground);view.setScaleX(1f);view.setScaleY(1f);
            }
        });
    }

    private Button makeButton(String label){
        Button button=new Button(this);button.setText(label);button.setTextSize(12);
        addButtonFocus(button);return button;
    }

    private void buildUi(){
        boolean portrait=isPortrait();
        root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);
        int horizontal=dp(portrait?14:30);
        root.setPadding(horizontal,dp(portrait?10:16),horizontal,dp(portrait?10:16));
        root.setBackgroundColor(Color.rgb(15,17,20));

        LinearLayout header=new LinearLayout(this);header.setGravity(Gravity.CENTER_VERTICAL);
        Button back=makeButton("VOLVER");back.setOnClickListener(v->finish());header.addView(back);
        TextView heading=text("  CLIPS · "+channel,portrait?18:22,true);
        heading.setSingleLine(true);heading.setEllipsize(android.text.TextUtils.TruncateAt.END);
        header.addView(heading,new LinearLayout.LayoutParams(0,-2,1));
        root.addView(header);

        LinearLayout filters=new LinearLayout(this);
        filters.setOrientation(portrait?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        filters.setGravity(Gravity.CENTER_VERTICAL);
        sortButton=makeButton("ORDEN: "+("date".equals(sort)?"RECIENTES":"MÁS VISTOS"));
        sortButton.setOnClickListener(this::showSortMenu);
        rangeButton=makeButton("PERÍODO: "+rangeLabel(range));
        rangeButton.setOnClickListener(this::showRangeMenu);
        LinearLayout.LayoutParams filterParams=new LinearLayout.LayoutParams(
                portrait?ViewGroup.LayoutParams.MATCH_PARENT:0,dp(42),portrait?0f:1f);
        filters.addView(sortButton,filterParams);
        LinearLayout.LayoutParams secondParams=new LinearLayout.LayoutParams(
                portrait?ViewGroup.LayoutParams.MATCH_PARENT:0,dp(42),portrait?0f:1f);
        if(portrait)secondParams.topMargin=dp(5);else secondParams.leftMargin=dp(8);
        filters.addView(rangeButton,secondParams);
        LinearLayout.LayoutParams filterRowParams=new LinearLayout.LayoutParams(-1,-2);
        filterRowParams.topMargin=dp(8);root.addView(filters,filterRowParams);

        scroll=new ScrollView(this);scroll.setFillViewport(false);
        list=new LinearLayout(this);list.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(list,new ScrollView.LayoutParams(-1,-2));
        LinearLayout.LayoutParams scrollParams=new LinearLayout.LayoutParams(-1,0,1);
        scrollParams.topMargin=dp(10);root.addView(scroll,scrollParams);
        setContentView(root);
    }

    private void showSortMenu(View anchor){
        PopupMenu menu=new PopupMenu(this,anchor);
        menu.getMenu().add(0,0,0,"Más vistos");
        menu.getMenu().add(0,1,1,"Más recientes");
        menu.setOnMenuItemClickListener(item->{
            sort=item.getItemId()==1?"date":"views";updateFilterLabels();scheduleLoad();return true;
        });menu.show();
    }

    private void showRangeMenu(View anchor){
        PopupMenu menu=new PopupMenu(this,anchor);
        menu.getMenu().add(0,0,0,"Último día");
        menu.getMenu().add(0,1,1,"Última semana");
        menu.getMenu().add(0,2,2,"Último mes");
        menu.getMenu().add(0,3,3,"Todo el tiempo");
        menu.setOnMenuItemClickListener(item->{
            switch(item.getItemId()){
                case 0:range="day";break;
                case 1:range="week";break;
                case 2:range="month";break;
                default:range="all";break;
            }
            updateFilterLabels();scheduleLoad();return true;
        });menu.show();
    }

    private void updateFilterLabels(){
        if(sortButton!=null)sortButton.setText("ORDEN: "+("date".equals(sort)?"RECIENTES":"MÁS VISTOS"));
        if(rangeButton!=null)rangeButton.setText("PERÍODO: "+rangeLabel(range));
    }

    private String rangeLabel(String value){
        switch(value){
            case "day":return "HOY";
            case "month":return "ÚLTIMO MES";
            case "all":return "TODO";
            default:return "ÚLTIMA SEMANA";
        }
    }

    private void scheduleLoad(){
        // Collapse rapid changes to both filters into one request.
        if(pendingFilterLoad!=null)filterHandler.removeCallbacks(pendingFilterLoad);
        final long generation=++loadGeneration;
        loadingClips=true;loadingMore=false;loadError=null;clips.clear();restoreScrollY=0;renderLoading();
        pendingFilterLoad=()->{
            pendingFilterLoad=null;
            final String requestedSort=sort;
            final String requestedRange=range;
            KickClipsResolver.load(channel,requestedSort,requestedRange,new KickClipsResolver.Callback(){
                @Override public void onSuccess(List<KickClipsResolver.Clip> result){
                    if(isFinishing() || generation!=loadGeneration)return;
                    loadingClips=false;loadError=null;clips=new ArrayList<>(result);renderClips();
                }
                @Override public void onError(String message){
                    if(isFinishing() || generation!=loadGeneration)return;
                    loadingClips=false;loadError=message;renderError(message);
                }
            });
        };
        filterHandler.postDelayed(pendingFilterLoad,300);
    }

    private void load(){scheduleLoad();}

    @Override protected void onDestroy(){
        if(pendingFilterLoad!=null)filterHandler.removeCallbacks(pendingFilterLoad);
        loadGeneration++;
        super.onDestroy();
    }

    private void renderLoading(){
        list.removeAllViews();list.addView(text("Cargando clips de KICK...",17,false));
    }

    private void renderError(String message){
        list.removeAllViews();list.addView(text(message,16,false));
        Button retry=makeButton("REINTENTAR");
        retry.setOnClickListener(v->load());
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-2,dp(46));p.topMargin=dp(12);
        list.addView(retry,p);
    }

    private void renderClips(){
        list.removeAllViews();
        list.addView(text(clips.size()+" clips encontrados · "+rangeLabel(range),13,false));
        for(KickClipsResolver.Clip clip:clips)addClip(clip);
        if(KickClipsResolver.hasMore(channel,sort,range)) {
            loadMoreButton=makeButton(loadingMore?"CARGANDO...":"CARGAR MÁS CLIPS");
            loadMoreButton.setEnabled(!loadingMore);
            loadMoreButton.setOnClickListener(v->loadMore());
            LinearLayout.LayoutParams moreParams=new LinearLayout.LayoutParams(-1,dp(48));
            moreParams.topMargin=dp(12);
            list.addView(loadMoreButton,moreParams);
        } else {
            loadMoreButton=null;
        }
        if(!hasTouch() && list.getChildCount()>1){
            View firstClip=list.getChildAt(1);firstClip.post(()->firstClip.requestFocus());
        }
        if(restoreScrollY>0)scroll.post(()->scroll.scrollTo(0,restoreScrollY));
    }

    private void loadMore(){
        if(loadingMore)return;
        loadingMore=true;
        int previousScroll=scroll.getScrollY();
        if(loadMoreButton!=null){loadMoreButton.setText("CARGANDO...");loadMoreButton.setEnabled(false);}
        final long generation=loadGeneration;
        KickClipsResolver.loadMore(channel,sort,range,new KickClipsResolver.Callback(){
            @Override public void onSuccess(List<KickClipsResolver.Clip> result){
                if(isFinishing() || generation!=loadGeneration)return;
                loadingMore=false;
                clips=new ArrayList<>(result);
                restoreScrollY=previousScroll;
                renderClips();
            }
            @Override public void onError(String message){
                if(isFinishing() || generation!=loadGeneration)return;
                loadingMore=false;
                Toast.makeText(ChannelClipsActivity.this,message,Toast.LENGTH_LONG).show();
                if(loadMoreButton!=null){loadMoreButton.setText("REINTENTAR CARGAR MÁS");loadMoreButton.setEnabled(true);}
            }
        });
    }

    private void addClip(KickClipsResolver.Clip clip){
        boolean portrait=isPortrait();
        LinearLayout row=new LinearLayout(this);
        row.setOrientation(portrait?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);row.setPadding(dp(8),dp(7),dp(8),dp(7));
        row.setBackgroundColor(Color.rgb(31,35,40));

        ImageView image=new ImageView(this);image.setBackgroundColor(Color.rgb(55,60,66));
        image.setScaleType(ImageView.ScaleType.CENTER_CROP);
        row.addView(image,portrait
                ?new LinearLayout.LayoutParams(-1,dp(190))
                :new LinearLayout.LayoutParams(dp(190),dp(106)));
        if(clip.thumbnail!=null && clip.thumbnail.startsWith("http"))loadImage(image,clip.thumbnail);

        LinearLayout info=new LinearLayout(this);info.setOrientation(LinearLayout.VERTICAL);
        info.setPadding(portrait?0:dp(12),portrait?dp(8):0,0,0);
        TextView title=text(clip.title,16,true);
        title.setMaxLines(2);title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        info.addView(title);
        TextView date=text("Fecha: "+clip.date,12,false);
        TextView time=text("Hora: "+clip.time,12,false);
        TextView stats=text(clip.duration+"  ·  "+clip.views+" vistas"
                +(clip.likes.length()>0?"  ·  "+clip.likes+" me gusta":""),12,false);
        info.addView(date);
        info.addView(time);
        info.addView(stats);
        row.addView(info,portrait
                ?new LinearLayout.LayoutParams(-1,-2)
                :new LinearLayout.LayoutParams(0,-2,1));

        row.setFocusable(true);row.setClickable(true);row.setFocusableInTouchMode(!hasTouch());
        final android.graphics.drawable.Drawable normal=row.getBackground();
        row.setOnFocusChangeListener((view,focused)->{
            if(focused){
                android.graphics.drawable.GradientDrawable selected=new android.graphics.drawable.GradientDrawable();
                selected.setColor(0xFF263D50);selected.setCornerRadius(dp(7));
                selected.setStroke(dp(3),0xFF42B8F4);view.setBackground(selected);
                view.setScaleX(1.01f);view.setScaleY(1.01f);
            }else{
                view.setBackground(normal);view.setScaleX(1f);view.setScaleY(1f);
            }
        });
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,portrait?-2:dp(120));
        p.topMargin=dp(7);list.addView(row,p);

        row.setOnClickListener(v->{
            if(KickClipsResolver.isPlayableUrl(clip.playback)){
                openClip(clip.title,clip.playback);return;
            }
            Toast.makeText(this,"Preparando clip...",Toast.LENGTH_SHORT).show();
            KickClipsResolver.resolvePlayback(clip.id,new KickClipsResolver.CallbackPlayback(){
                @Override public void onSuccess(String url){
                    if(!isFinishing())openClip(clip.title,url);
                }
                @Override public void onError(String message){
                    if(!isFinishing())Toast.makeText(ChannelClipsActivity.this,message,Toast.LENGTH_LONG).show();
                }
            });
        });
    }

    private void openClip(String title,String url){
        Intent intent=new Intent(this,StreamPlayerActivity.class);
        intent.putExtra(StreamPlayerActivity.EXTRA_CHANNEL,channel);
        intent.putExtra(StreamPlayerActivity.EXTRA_VOD_TITLE,title);
        intent.putExtra(StreamPlayerActivity.EXTRA_MEDIA_URL,url);
        intent.putExtra(StreamPlayerActivity.EXTRA_MEDIA_KIND,"clip");
        startActivity(intent);
    }

    private void loadImage(ImageView target,String imageUrl){
        target.setTag(imageUrl);
        new Thread(()->{
            HttpURLConnection connection=null;
            try{
                connection=(HttpURLConnection)new URL(imageUrl).openConnection();
                connection.setConnectTimeout(10000);connection.setReadTimeout(15000);
                connection.setInstanceFollowRedirects(true);
                connection.setRequestProperty("User-Agent",KickVodResolver.VOD_USER_AGENT);
                connection.setRequestProperty("Referer","https://kick.com/");
                connection.connect();
                if(connection.getResponseCode()<200 || connection.getResponseCode()>=300)return;
                Bitmap bitmap=BitmapFactory.decodeStream(connection.getInputStream());
                if(bitmap!=null)runOnUiThread(()->{
                    if(!isFinishing() && imageUrl.equals(target.getTag()))target.setImageBitmap(bitmap);
                });
            }catch(Exception ignored){
            }finally{
                if(connection!=null)connection.disconnect();
            }
        },"KickClipThumbnail").start();
    }
}
