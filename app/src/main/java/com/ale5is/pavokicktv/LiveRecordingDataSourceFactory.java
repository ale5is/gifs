package com.ale5is.pavokicktv;

import android.net.Uri;

import com.google.android.exoplayer2.C;
import com.google.android.exoplayer2.upstream.DataSource;
import com.google.android.exoplayer2.upstream.DataSpec;
import com.google.android.exoplayer2.upstream.TransferListener;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;

/**
 * Keeps KICK's ongoing recording playlist open as an HLS EVENT playlist.
 * KICK returns the full recording from segment zero, but marks each response
 * with EXT-X-ENDLIST. Removing that final marker lets ExoPlayer reload the
 * playlist and discover newly appended segments without losing the timeline.
 */
public final class LiveRecordingDataSourceFactory implements DataSource.Factory {
    public interface EnabledProvider {
        boolean isEnabled();
    }

    private final DataSource.Factory upstreamFactory;
    private final EnabledProvider enabledProvider;

    public LiveRecordingDataSourceFactory(DataSource.Factory upstreamFactory,
                                          EnabledProvider enabledProvider) {
        this.upstreamFactory = upstreamFactory;
        this.enabledProvider = enabledProvider;
    }

    @Override
    public DataSource createDataSource() {
        return new LiveRecordingDataSource(upstreamFactory.createDataSource(), enabledProvider);
    }

    private static final class LiveRecordingDataSource implements DataSource {
        private final DataSource upstream;
        private final EnabledProvider enabledProvider;
        private byte[] rewrittenPlaylist;
        private int playlistPosition;
        private Uri resolvedUri;
        private Map<String, List<String>> responseHeaders;

        LiveRecordingDataSource(DataSource upstream, EnabledProvider enabledProvider) {
            this.upstream = upstream;
            this.enabledProvider = enabledProvider;
        }

        @Override
        public void addTransferListener(TransferListener transferListener) {
            upstream.addTransferListener(transferListener);
        }

        @Override
        public long open(DataSpec dataSpec) throws IOException {
            long upstreamLength = upstream.open(dataSpec);
            resolvedUri = upstream.getUri();
            responseHeaders = upstream.getResponseHeaders();
            if (!enabledProvider.isEnabled() || !isMediaPlaylist(dataSpec.uri)) {
                return upstreamLength;
            }

            ByteArrayOutputStream output = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int count;
            while ((count = upstream.read(buffer, 0, buffer.length)) != C.RESULT_END_OF_INPUT) {
                output.write(buffer, 0, count);
            }

            String playlist = new String(output.toByteArray(), StandardCharsets.UTF_8);
            if (playlist.contains("#EXT-X-PLAYLIST-TYPE:EVENT")
                    && playlist.contains("#EXT-X-ENDLIST")
                    && playlist.contains("#EXTINF:")) {
                playlist = playlist.replace("#EXT-X-ENDLIST", "");
            }
            // Keep the bytes available after consuming the upstream response. Master
            // playlists and ordinary VOD/subtitle playlists are returned unchanged.
            rewrittenPlaylist = playlist.getBytes(StandardCharsets.UTF_8);
            playlistPosition = 0;
            upstream.close();
            return rewrittenPlaylist.length;
        }

        private boolean isMediaPlaylist(Uri uri) {
            String path = uri == null ? null : uri.getLastPathSegment();
            return path != null && path.toLowerCase(java.util.Locale.US).endsWith(".m3u8");
        }

        @Override
        public int read(byte[] buffer, int offset, int length) throws IOException {
            if (rewrittenPlaylist == null) return upstream.read(buffer, offset, length);
            if (playlistPosition >= rewrittenPlaylist.length) return C.RESULT_END_OF_INPUT;
            int count = Math.min(length, rewrittenPlaylist.length - playlistPosition);
            System.arraycopy(rewrittenPlaylist, playlistPosition, buffer, offset, count);
            playlistPosition += count;
            return count;
        }

        @Override
        public Uri getUri() {
            return resolvedUri != null ? resolvedUri : upstream.getUri();
        }

        @Override
        public Map<String, List<String>> getResponseHeaders() {
            return responseHeaders != null ? responseHeaders : upstream.getResponseHeaders();
        }

        @Override
        public void close() throws IOException {
            rewrittenPlaylist = null;
            playlistPosition = 0;
            upstream.close();
        }
    }
}
