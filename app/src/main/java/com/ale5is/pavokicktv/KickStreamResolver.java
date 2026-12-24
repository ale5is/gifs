package com.ale5is.pavokicktv;

import android.os.Handler;
import android.os.Looper;
import org.json.JSONException;
import org.json.JSONObject;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import java.io.IOException;
import java.util.concurrent.TimeUnit;

public final class KickStreamResolver {
    public static final String USER_AGENT = "Mozilla/5.0 (Linux; Android 5.1; TV) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/70.0.3538.80 Safari/537.36";
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final OkHttpClient CLIENT = new OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .followRedirects(true)
            .build();

    public interface Callback {
        void onSuccess(String url);
        void onError(String message);
    }

    private KickStreamResolver() {}

    public static void resolve(String channel, Callback callback) {
        new Thread(() -> {
            try {
                String playbackUrl;
                try {
                    // Kick's current live endpoint returns a freshly signed playback URL.
                    playbackUrl = requestPlaybackUrl(
                            "https://kick.com/api/v2/channels/" + channel + "/livestream", false, channel);
                } catch (IOException currentEndpointError) {
                    // Keep compatibility with the channel endpoint used by older Kick clients.
                    playbackUrl = requestPlaybackUrl(
                            "https://kick.com/api/v2/channels/" + channel, true, channel);
                }
                final String result = playbackUrl;
                MAIN.post(() -> callback.onSuccess(result));
            } catch (Exception error) {
                final String message = error.getMessage() == null ? "Error al consultar KICK." : error.getMessage();
                MAIN.post(() -> callback.onError(message));
            }
        }, "KickStreamResolver").start();
    }

    private static String requestPlaybackUrl(String endpoint, boolean requireLivestream, String channel)
            throws IOException {
        Request request = new Request.Builder()
                .url(endpoint)
                .header("User-Agent", USER_AGENT)
                .header("Accept", "application/json, text/plain, */*")
                .header("Referer", "https://kick.com/" + channel)
                .build();
        try (Response response = CLIENT.newCall(request).execute()) {
            if (!response.isSuccessful()) {
                throw new IOException("KICK rechazó la consulta (HTTP " + response.code() + ").");
            }
            if (response.body() == null) throw new IOException("KICK devolvió una respuesta vacía.");
            JSONObject json;
            try {
                json = new JSONObject(response.body().string());
            } catch (JSONException malformedResponse) {
                throw new IOException("KICK devolvió una respuesta de directo no válida.", malformedResponse);
            }
            JSONObject data = json.optJSONObject("data");
            String playbackUrl = json.optString("playback_url", "");
            if (playbackUrl.length() == 0 && data != null) {
                playbackUrl = data.optString("playback_url", "");
            }
            if (requireLivestream && json.optJSONObject("livestream") == null) {
                throw new IOException("El canal está desconectado.");
            }
            if (playbackUrl.length() == 0 || !playbackUrl.startsWith("https://")
                    || !playbackUrl.contains(".m3u8")) {
                throw new IOException("KICK no devolvió una URL HLS válida.");
            }
            return playbackUrl;
        }
    }
}
