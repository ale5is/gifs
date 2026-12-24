package com.ale5is.pavokicktv;

import android.os.Handler;
import android.os.Looper;
import org.json.JSONArray;
import org.json.JSONObject;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;

public final class KickVodResolver {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    public static final String VOD_USER_AGENT = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36";
    private static final MediaType JSON = MediaType.parse("application/json; charset=utf-8");
    private static final OkHttpClient CLIENT = new OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true)
            .build();

    public static final class Vod {
        public final String uuid;
        public final String title;
        public final String date;
        public final String duration;
        public final String views;
        public final String thumbnail;
        public final String source;

        Vod(String uuid, String title, String date, String duration, String views,
            String thumbnail, String source) {
            this.uuid = uuid;
            this.title = title;
            this.date = date;
            this.duration = duration;
            this.views = views;
            this.thumbnail = thumbnail;
            this.source = source;
        }
    }

    public interface ListCallback {
        void onSuccess(List<Vod> videos);
        void onError(String message);
    }

    public interface PlaybackCallback {
        void onSuccess(String url);
        void onError(String message);
    }

    public interface LiveCallback {
        void onResult(boolean live);
    }

    public interface LiveRecordingCallback {
        void onSuccess(String url);
        void onError(String message);
    }

    private KickVodResolver() {}

    public static void checkLive(String channel, LiveCallback callback) {
        new Thread(() -> {
            boolean live = false;
            try {
                JSONObject root = getJson("https://kick.com/api/v2/channels/" + channel,
                        "https://kick.com/" + channel);
                JSONObject livestream = root.optJSONObject("livestream");
                live = livestream != null && !livestream.isNull("id");
            } catch (Exception ignored) {
            }
            final boolean result = live;
            MAIN.post(() -> callback.onResult(result));
        }, "KickLiveStatus").start();
    }

    /**
     * Resolves the recording that KICK is building for the current live broadcast.
     * Unlike the channel playback_url, recording_url exposes the complete timeline
     * accumulated from the beginning of the ongoing broadcast.
     */
    public static void resolveLiveRecording(String channel, LiveRecordingCallback callback) {
        new Thread(() -> {
            try {
                JSONObject channelData = getJson("https://kick.com/api/v2/channels/" + channel,
                        "https://kick.com/" + channel);
                String creatorId = first(channelData, "id");
                if (creatorId.length() == 0) {
                    creatorId = first(channelData.optJSONObject("user"), "id");
                }
                if (creatorId.length() == 0) {
                    throw new IOException("KICK no devolvió el identificador del canal.");
                }

                JSONObject list = getJson("https://web.kick.com/api/v1/channels/" + creatorId + "/videos",
                        "https://kick.com/" + channel + "/videos");
                JSONArray videos = parseVideoArray(list);
                if (videos == null) throw new IOException("KICK no devolvió la lista de grabaciones.");

                JSONObject ongoing = null;
                for (int i = 0; i < videos.length(); i++) {
                    JSONObject item = videos.optJSONObject(i);
                    if (item != null && (item.optBoolean("is_live", false)
                            || item.optBoolean("isLive", false))) {
                        ongoing = item;
                        break;
                    }
                }
                if (ongoing == null) {
                    throw new IOException("KICK todavía no publicó la grabación de este directo.");
                }

                String videoId = first(ongoing, "id", "uuid", "video_uuid");
                if (!isVideoId(videoId)) throw new IOException("KICK devolvió un ID de grabación no válido.");
                String recordingUrl = first(ongoing, "recording_url");
                if (!isHlsUrl(recordingUrl)) {
                    JSONObject detail = getJson("https://web.kick.com/api/v1/channels/" + creatorId
                                    + "/videos/" + videoId,
                            "https://kick.com/" + channel + "/videos/" + videoId);
                    JSONObject data = detail.optJSONObject("data");
                    recordingUrl = first(data, "recording_url");
                    if (recordingUrl.length() == 0) recordingUrl = first(detail, "recording_url");
                }
                if (!isHlsUrl(recordingUrl)) {
                    throw new IOException("KICK no entregó recording_url para el directo en curso.");
                }
                final String resultUrl = recordingUrl;
                MAIN.post(() -> callback.onSuccess(resultUrl));
            } catch (Exception error) {
                String message = error.getMessage() == null
                        ? "No se pudo resolver la grabación del directo." : error.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        }, "KickLiveRecording").start();
    }

    public static void load(String channel, ListCallback callback) {
        new Thread(() -> {
            try {
                // Kick's current public VOD listing is keyed by the numeric creator ID.
                JSONObject channelData = getJson("https://kick.com/api/v2/channels/" + channel,
                        "https://kick.com/" + channel);
                String creatorId = first(channelData, "id");
                if (creatorId.length() == 0) {
                    JSONObject user = channelData.optJSONObject("user");
                    creatorId = first(user, "id");
                }
                if (creatorId.length() == 0) {
                    throw new IOException("KICK no devolvió el identificador del canal.");
                }

                JSONObject root = getJson("https://web.kick.com/api/v1/channels/" + creatorId + "/videos",
                        "https://kick.com/" + channel + "/videos");
                JSONArray videos = parseVideoArray(root);
                if (videos == null) {
                    throw new IOException("KICK devolvió un formato de historial que no reconocemos.");
                }

                List<Vod> result = new ArrayList<>();
                for (int i = 0; i < videos.length(); i++) {
                    JSONObject item = videos.optJSONObject(i);
                    if (item == null) continue;
                    String uuid = first(item, "id", "uuid", "video_uuid");
                    if (!isVideoId(uuid)) continue;

                    String title = first(item, "title", "session_title", "livestream_title");
                    if (title.length() == 0) title = "Directo anterior";
                    String date = first(item, "start_time", "created_at", "started_at");
                    String duration = first(item, "duration", "duration_seconds", "duration_ms");
                    String views = first(item, "viewer_count", "view_count", "views");
                    String source = directHls(item);
                    String thumbnail = thumbnail(item);
                    result.add(new Vod(uuid, title, date,
                            formatDuration(duration, item.has("duration_ms")),
                            views.length() == 0 ? "—" : views, thumbnail, source));
                }

                if (result.isEmpty()) {
                    throw new IOException("No se encontraron emisiones públicas para este canal.");
                }
                MAIN.post(() -> callback.onSuccess(result));
            } catch (Exception error) {
                String message = error.getMessage() == null
                        ? "No se pudo cargar el historial de KICK." : error.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        }, "KickVodList").start();
    }

    private static JSONObject getJson(String url, String referer) throws Exception {
        Request request = new Request.Builder().url(url)
                .header("User-Agent", VOD_USER_AGENT)
                .header("Accept", "application/json, text/plain, */*")
                .header("Referer", referer)
                .header("Origin", "https://kick.com")
                .build();
        try (Response response = CLIENT.newCall(request).execute()) {
            if (response.body() == null) throw new IOException("KICK devolvió una respuesta vacía.");
            String body = response.body().string();
            if (!response.isSuccessful()) {
                String detail = apiError(body);
                throw new IOException(detail.length() == 0
                        ? "KICK rechazó la consulta (HTTP " + response.code() + ")." : detail);
            }
            return new JSONObject(body);
        }
    }

    private static JSONArray parseVideoArray(JSONObject root) {
        JSONArray videos = root.optJSONArray("data");
        if (videos == null) videos = root.optJSONArray("videos");
        if (videos == null) {
            JSONObject data = root.optJSONObject("data");
            if (data != null) {
                videos = data.optJSONArray("videos");
                if (videos == null) videos = data.optJSONArray("data");
            }
        }
        return videos;
    }

    public static void resolvePlayback(String uuid, String source, PlaybackCallback callback) {
        new Thread(() -> {
            try {
                if (!isVideoId(uuid)) throw new IOException("El identificador de este VOD no es válido.");

                JSONObject payload = new JSONObject();
                JSONObject videoPlayer = new JSONObject();
                videoPlayer.put("player", new JSONObject());
                payload.put("video_player", videoPlayer);
                payload.put("video_session", new JSONObject());
                JSONObject userSession = new JSONObject();
                userSession.put("non_personalised_ads", true);
                payload.put("user_session", userSession);

                Request request = new Request.Builder()
                        .url("https://web.kick.com/api/v1/stream/" + uuid + "/playback")
                        .post(RequestBody.create(JSON, payload.toString()))
                        .header("User-Agent", VOD_USER_AGENT)
                        .header("Accept", "application/json, text/plain, */*")
                        .header("Content-Type", "application/json")
                        .header("Origin", "https://kick.com")
                        .header("Referer", "https://kick.com/")
                        .build();

                String playback = "";
                try (Response response = CLIENT.newCall(request).execute()) {
                    if (response.body() == null) throw new IOException("KICK devolvió una respuesta vacía al resolver el VOD.");
                    String body = response.body().string();
                    JSONObject root;
                    try {
                        root = new JSONObject(body);
                    } catch (Exception parseError) {
                        throw new IOException("KICK devolvió una respuesta de reproducción no válida (HTTP "
                                + response.code() + ").");
                    }
                    if (!response.isSuccessful()) {
                        String detail = apiError(body);
                        throw new IOException(detail.length() == 0
                                ? "KICK no pudo resolver este VOD (HTTP " + response.code() + ")." : detail);
                    }
                    JSONObject playbackObject = root.optJSONObject("playback_url");
                    if (playbackObject != null) playback = first(playbackObject, "vod");
                    if (playback.length() == 0) {
                        String detail = apiError(body);
                        if (detail.length() > 0) throw new IOException(detail);
                    }
                }

                // A direct URL is accepted only when Kick actually supplied an HLS manifest.
                if (playback.length() == 0 && isHlsUrl(source)) playback = source.trim();
                if (!isHlsUrl(playback)) {
                    throw new IOException("KICK no entregó playback_url.vod para este video. Puede ser privado, estar restringido o seguir en procesamiento.");
                }
                final String result = playback;
                MAIN.post(() -> callback.onSuccess(result));
            } catch (Exception error) {
                String message = error.getMessage() == null
                        ? "No se pudo abrir este video." : error.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        }, "KickVodPlayback").start();
    }

    private static String apiError(String body) {
        try {
            JSONObject root = new JSONObject(body);
            JSONObject data = root.optJSONObject("data");
            if (data != null) {
                String type = first(data, "type");
                String details = first(data, "details", "message");
                if (type.length() > 0 && details.length() > 0) return type + ": " + details;
                if (details.length() > 0) return details;
                if (type.length() > 0) return type;
            }
            return first(root, "message", "error");
        } catch (Exception ignored) {
            return "";
        }
    }

    private static String directHls(JSONObject item) {
        String value = first(item, "recording_url", "source", "video_url", "hls_url", "m3u8_url");
        if (isHlsUrl(value)) return value;
        JSONObject playback = item.optJSONObject("playback_url");
        if (playback != null) {
            value = first(playback, "vod", "url");
            if (isHlsUrl(value)) return value;
        }
        return "";
    }

    private static String thumbnail(JSONObject item) {
        String value = first(item, "thumbnail_url", "thumbnail_src", "thumbnailUrl", "preview_url", "cover_url");
        if (value.length() > 0) return value;
        JSONObject thumb = item.optJSONObject("thumbnail");
        if (thumb != null) {
            value = first(thumb, "src", "url", "source");
            if (value.length() > 0) return value;
            String srcSet = first(thumb, "srcSet");
            if (srcSet.length() > 0) {
                String firstSource = srcSet.split(",")[0].trim();
                int space = firstSource.indexOf(' ');
                return space > 0 ? firstSource.substring(0, space) : firstSource;
            }
        }
        Object raw = item.opt("thumbnail");
        if (raw instanceof String) {
            String text = ((String) raw).trim();
            if (text.startsWith("https://") || text.startsWith("http://")) return text;
        }
        return "";
    }

    private static boolean isHlsUrl(String value) {
        if (value == null) return false;
        String url = value.trim();
        return (url.startsWith("https://") || url.startsWith("http://"))
                && url.toLowerCase(java.util.Locale.US).contains(".m3u8");
    }

    private static boolean isVideoId(String value) {
        if (value == null) return false;
        String id = value.trim();
        return id.matches("(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
                || id.matches("(?i)[0-9a-z]{26}");
    }

    private static String formatDuration(String raw, boolean milliseconds) {
        if (raw == null || raw.length() == 0) return "—";
        try {
            long value = Long.parseLong(raw);
            long seconds = milliseconds ? value / 1000L : value;
            if (seconds < 0) return raw;
            long hours = seconds / 3600L;
            long minutes = (seconds % 3600L) / 60L;
            long remaining = seconds % 60L;
            if (hours > 0) return String.format(java.util.Locale.US, "%d:%02d:%02d", hours, minutes, remaining);
            return String.format(java.util.Locale.US, "%d:%02d", minutes, remaining);
        } catch (Exception ignored) {
            return raw;
        }
    }

    private static String first(JSONObject object, String... keys) {
        if (object == null) return "";
        for (String key : keys) {
            Object value = object.opt(key);
            if (value == null || value == JSONObject.NULL || value instanceof JSONObject || value instanceof JSONArray) continue;
            String text = String.valueOf(value).trim();
            if (text.length() > 0 && !"0".equals(text)) return text;
        }
        return "";
    }
}
