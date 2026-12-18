package com.ale5is.pavokicktv;

import android.os.Handler;
import android.os.Looper;
import org.json.JSONArray;
import org.json.JSONObject;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.text.ParsePosition;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Map;
import java.util.HashMap;
import java.util.Set;
import java.util.concurrent.TimeUnit;

public final class KickClipsResolver {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final OkHttpClient CLIENT = new OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS).readTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true).build();
    private static final String UA = KickVodResolver.VOD_USER_AGENT;
    private static final int MAX_PAGES = 3;
    private static final long CACHE_TTL_MS = 3 * 60 * 1000L;
    private static final Map<String, String> CREATOR_CACHE = new HashMap<>();
    private static final Map<String, CachedClips> CLIP_CACHE = new HashMap<>();

    private static final class CachedClips {
        final long savedAt;
        final List<Clip> clips;
        final String creatorId;
        final String nextCursor;
        CachedClips(List<Clip> clips, String creatorId, String nextCursor) {
            this.savedAt=System.currentTimeMillis();
            this.clips=new ArrayList<>(clips);
            this.creatorId=creatorId;
            this.nextCursor=nextCursor;
        }
    }

    public static final class Clip {
        public final String id, title, thumbnail, playback, date, time, duration, views, likes;
        Clip(String id, String title, String thumbnail, String playback,
             String date, String time, String duration, String views, String likes) {
            this.id=id; this.title=title; this.thumbnail=thumbnail; this.playback=playback;
            this.date=date; this.time=time; this.duration=duration; this.views=views; this.likes=likes;
        }
    }
    public interface Callback { void onSuccess(List<Clip> clips); void onError(String message); }
    public interface CallbackPlayback { void onSuccess(String url); void onError(String message); }
    private KickClipsResolver() {}

    public static void load(String channel, Callback callback) {
        load(channel, "views", "week", callback);
    }

    public static void load(String channel, String sort, String range, Callback callback) {
        new Thread(() -> {
            try {
                String cacheKey=channel.toLowerCase(Locale.ROOT)+"|"+sort+"|"+range;
                synchronized (CLIP_CACHE) {
                    CachedClips cached=CLIP_CACHE.get(cacheKey);
                    if(cached!=null && System.currentTimeMillis()-cached.savedAt<CACHE_TTL_MS) {
                        List<Clip> copy=new ArrayList<>(cached.clips);
                        MAIN.post(() -> callback.onSuccess(copy));
                        return;
                    }
                }

                String creatorId;
                synchronized (CREATOR_CACHE) { creatorId=CREATOR_CACHE.get(channel.toLowerCase(Locale.ROOT)); }
                if(creatorId==null) {
                    JSONObject channelData = getJson("https://kick.com/api/v2/channels/" + channel,
                            "https://kick.com/" + channel + "/clips");
                    creatorId = first(channelData, "id");
                    if (creatorId.length() == 0) creatorId = first(channelData.optJSONObject("user"), "id");
                    if (creatorId.length() == 0)
                        throw new IOException("KICK no devolvió el identificador del canal.");
                    synchronized (CREATOR_CACHE) { CREATOR_CACHE.put(channel.toLowerCase(Locale.ROOT),creatorId); }
                }

                List<Clip> clips = new ArrayList<>();
                Set<String> seen = new HashSet<>();
                String cursor = null;
                // Kick uses cursor pagination. Bound the loop defensively in case the
                // endpoint repeats a cursor or stops advancing.
                boolean hasMore = false;
                for (int page=0; page<MAX_PAGES; page++) {
                    HttpUrl.Builder url = HttpUrl.parse("https://web.kick.com/api/v1/channels/"
                            + creatorId + "/clips").newBuilder()
                            .addQueryParameter("sort", "date".equals(sort) ? "date" : "views")
                            .addQueryParameter("time", validRange(range));
                    if (cursor != null) url.addQueryParameter("cursor", cursor);
                    JSONObject root = getJson(url.build().toString(),
                            "https://kick.com/" + channel + "/clips");
                    JSONObject data = root.optJSONObject("data");
                    JSONArray items = data == null ? null : data.optJSONArray("clips");
                    if (items == null) items = root.optJSONArray("clips");
                    if (items == null && root.opt("data") instanceof JSONArray)
                        items = root.optJSONArray("data");
                    if (items == null)
                        throw new IOException("KICK devolvió un formato de clips que no reconocemos.");

                    for (int i=0; i<items.length(); i++) {
                        JSONObject item = items.optJSONObject(i);
                        if (item == null) continue;
                        String id = first(item, "id", "slug");
                        if (id.length() == 0 || !seen.add(id)) continue;
                        String title = first(item, "title", "clip_title");
                        if (title.length() == 0) title = "Clip de " + channel;
                        String thumb = first(item, "thumbnail_url", "thumbnail_src", "thumbnailUrl");
                        if (thumb.length() == 0) {
                            JSONObject thumbnail = item.optJSONObject("thumbnail");
                            if (thumbnail != null) thumb = first(thumbnail, "src", "url");
                            else thumb = first(item, "thumbnail");
                        }
                        String playback = first(item, "playback_url", "clip_url", "video_url", "source");
                        String duration = first(item, "duration_seconds", "duration", "durationSeconds");
                        String views = first(item, "view_count", "views", "views_count");
                        String likes = first(item, "likes", "likes_count", "like_count");
                        String[] dateTime=formatDateTime(first(item, "created_at", "createdAt"));
                        clips.add(new Clip(id, title, thumb, playback,
                                dateTime[0], dateTime[1], formatDuration(duration),
                                views.length()==0 ? "—" : views,
                                likes.length()==0 ? "" : likes));
                    }

                    String next = data == null ? "" : first(data, "cursor", "next_cursor");
                    if (next.length() == 0 || next.equals(cursor)) { cursor = null; break; }
                    cursor = next;
                    hasMore = page == MAX_PAGES - 1;
                }

                if (clips.isEmpty()) throw new IOException("Este canal no tiene clips públicos en el período seleccionado.");
                synchronized (CLIP_CACHE) { CLIP_CACHE.put(cacheKey,new CachedClips(clips,creatorId,hasMore?cursor:null)); }
                List<Clip> result=new ArrayList<>(clips);
                MAIN.post(() -> callback.onSuccess(result));
            } catch (Exception e) {
                String message = e.getMessage()==null ? "No se pudieron cargar los clips de KICK." : e.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        }, "KickClipsList").start();
    }

    public static boolean hasMore(String channel,String sort,String range) {
        String key=channel.toLowerCase(Locale.ROOT)+"|"+sort+"|"+range;
        synchronized(CLIP_CACHE) {
            CachedClips cached=CLIP_CACHE.get(key);
            return cached!=null && cached.nextCursor!=null;
        }
    }

    public static void loadMore(String channel, String sort, String range, Callback callback) {
        new Thread(() -> {
            try {
                String cacheKey=channel.toLowerCase(Locale.ROOT)+"|"+sort+"|"+range;
                CachedClips cached;
                synchronized (CLIP_CACHE) { cached=CLIP_CACHE.get(cacheKey); }
                if(cached==null || cached.nextCursor==null) {
                    List<Clip> existing=cached==null?new ArrayList<>():new ArrayList<>(cached.clips);
                    MAIN.post(() -> callback.onSuccess(existing));
                    return;
                }
                HttpUrl url=HttpUrl.parse("https://web.kick.com/api/v1/channels/"
                        +cached.creatorId+"/clips").newBuilder()
                        .addQueryParameter("sort","date".equals(sort)?"date":"views")
                        .addQueryParameter("time",validRange(range))
                        .addQueryParameter("cursor",cached.nextCursor).build();
                JSONObject root=getJson(url.toString(),"https://kick.com/"+channel+"/clips");
                JSONObject data=root.optJSONObject("data");
                JSONArray items=data==null?null:data.optJSONArray("clips");
                if(items==null)items=root.optJSONArray("clips");
                if(items==null && root.opt("data") instanceof JSONArray)items=root.optJSONArray("data");
                if(items==null)throw new IOException("KICK devolvió un formato de clips que no reconocemos.");
                List<Clip> clips=new ArrayList<>(cached.clips);
                Set<String> seen=new HashSet<>();
                for(Clip clip:clips)seen.add(clip.id);
                appendClips(items,channel,clips,seen);
                String next=data==null?"":first(data,"cursor","next_cursor");
                if(next.equals(cached.nextCursor))next="";
                CachedClips updated=new CachedClips(clips,cached.creatorId,next.length()==0?null:next);
                synchronized(CLIP_CACHE){CLIP_CACHE.put(cacheKey,updated);}
                List<Clip> result=new ArrayList<>(clips);
                MAIN.post(() -> callback.onSuccess(result));
            } catch(Exception e) {
                String message=e.getMessage()==null?"No se pudieron cargar más clips.":e.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        },"KickClipsMore").start();
    }

    private static void appendClips(JSONArray items,String channel,List<Clip> clips,Set<String> seen) {
        for(int i=0;i<items.length();i++) {
            JSONObject item=items.optJSONObject(i);
            if(item==null)continue;
            String id=first(item,"id","slug");
            if(id.length()==0 || !seen.add(id))continue;
            String title=first(item,"title","clip_title");
            if(title.length()==0)title="Clip de "+channel;
            String thumb=first(item,"thumbnail_url","thumbnail_src","thumbnailUrl");
            if(thumb.length()==0) {
                JSONObject thumbnail=item.optJSONObject("thumbnail");
                if(thumbnail!=null)thumb=first(thumbnail,"src","url");
                else thumb=first(item,"thumbnail");
            }
            String playback=first(item,"playback_url","clip_url","video_url","source");
            String duration=first(item,"duration_seconds","duration","durationSeconds");
            String views=first(item,"view_count","views","views_count");
            String likes=first(item,"likes","likes_count","like_count");
            String[] dateTime=formatDateTime(first(item,"created_at","createdAt"));
            clips.add(new Clip(id,title,thumb,playback,dateTime[0],dateTime[1],
                    formatDuration(duration),views.length()==0?"—":views,likes.length()==0?"":likes));
        }
    }

    public static void resolvePlayback(String id, CallbackPlayback callback) {
        new Thread(() -> {
            try {
                if (id == null || !id.startsWith("clip_"))
                    throw new IOException("El identificador del clip no es válido.");
                JSONObject root = getJson("https://kick.com/api/v2/clips/" + id, "https://kick.com/");
                JSONObject clip = root.optJSONObject("clip");
                JSONObject data = root.optJSONObject("data");
                if (clip == null && data != null) clip = data.optJSONObject("clip");
                String url = first(clip, "playback_url", "clip_url", "video_url", "source");
                if (url.length() == 0) url = first(root, "playback_url", "clip_url", "video_url", "source");
                if (!isPlayableUrl(url))
                    throw new IOException("KICK no entregó una URL reproducible para este clip.");
                final String result = url;
                MAIN.post(() -> callback.onSuccess(result));
            } catch (Exception e) {
                String message = e.getMessage()==null ? "No se pudo resolver el clip." : e.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        }, "KickClipPlayback").start();
    }

    private static JSONObject getJson(String url, String referer) throws Exception {
        Request request = new Request.Builder().url(url)
                .header("User-Agent", UA)
                .header("Accept", "application/json, text/plain, */*")
                .header("Origin", "https://kick.com")
                .header("Referer", referer)
                .build();
        try (Response response = CLIENT.newCall(request).execute()) {
            if (response.body()==null) throw new IOException("KICK devolvió una respuesta vacía.");
            String body = response.body().string();
            if (!response.isSuccessful())
                throw new IOException("KICK rechazó los clips (HTTP " + response.code() + ").");
            return new JSONObject(body);
        }
    }

    public static boolean isPlayableUrl(String value) {
        if (value == null) return false;
        HttpUrl parsed = HttpUrl.parse(value.trim());
        if (parsed == null || !("https".equals(parsed.scheme()) || "http".equals(parsed.scheme()))) return false;
        String host = parsed.host().toLowerCase(java.util.Locale.ROOT);
        String path = parsed.encodedPath().toLowerCase(java.util.Locale.ROOT);
        // Kick sometimes serves clip MP4s from clips.kick.com without a file extension.
        return path.contains(".m3u8") || path.contains(".mp4") || "clips.kick.com".equals(host);
    }

    private static String validRange(String range) {
        if ("day".equals(range) || "week".equals(range) || "month".equals(range) || "all".equals(range))
            return range;
        return "week";
    }
    private static String first(JSONObject object, String... keys) {
        if (object == null) return "";
        for (String key : keys) {
            Object value = object.opt(key);
            if (value == null || value == JSONObject.NULL || value instanceof JSONObject || value instanceof JSONArray)
                continue;
            String text = String.valueOf(value).trim();
            if (text.length()>0 && !"0".equals(text)) return text;
        }
        return "";
    }
    private static String[] formatDateTime(String raw) {
        if(raw==null || raw.trim().isEmpty()) return new String[]{"Fecha no disponible","Hora no disponible"};
        String value=raw.trim();
        String[] patterns={"yyyy-MM-dd'T'HH:mm:ss.SSSX","yyyy-MM-dd'T'HH:mm:ssX",
                "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'","yyyy-MM-dd'T'HH:mm:ss'Z'",
                "yyyy-MM-dd HH:mm:ss"};
        for(String pattern:patterns) {
            try {
                SimpleDateFormat parser=new SimpleDateFormat(pattern,Locale.US);
                parser.setLenient(false);
                ParsePosition position=new ParsePosition(0);
                Date parsed=parser.parse(value,position);
                if(parsed!=null && position.getIndex()==value.length()) {
                    SimpleDateFormat dateFormat=new SimpleDateFormat("dd/MM/yyyy",new Locale("es","AR"));
                    SimpleDateFormat timeFormat=new SimpleDateFormat("HH:mm",new Locale("es","AR"));
                    return new String[]{dateFormat.format(parsed),timeFormat.format(parsed)};
                }
            } catch(Exception ignored) {}
        }
        return new String[]{value,"Hora no disponible"};
    }

    private static String formatDuration(String raw) {
        try {
            long seconds = Long.parseLong(raw);
            return String.format(java.util.Locale.ROOT, "%d:%02d", seconds/60, seconds%60);
        } catch (Exception e) {
            return raw.length()==0 ? "Clip" : raw;
        }
    }
}
