package com.onlinectr.launcher;

import android.content.Context;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Locale;

final class OnlineCtrUpdater {
    interface Listener {
        void log(String text);
        void progress(int value);
    }

    private static final String URL_GASMOXIAN_XDELTA = "https://github.com/kkv0n/Penguin-MODSK/releases/download/Patch/octr_gasmoxian.xdelta";
    private static final String URL_GASMOXIAN_VERSION = "https://raw.githubusercontent.com/kkv0n/Gasmox-Launcher/main/update.json";
    // Keep a digest pin for the currently published asset, but follow the
    // official Gasmox-Launcher manifest for later xdelta_version updates.
    private static final String GASMOXIAN_PINNED_VERSION = "1.0.3";
    private static final String GASMOXIAN_PATCH_REVISION = "protocol3-20260427";
    private static final long GASMOXIAN_PATCH_SIZE_BYTES = 2164811L;
    private static final String GASMOXIAN_PATCH_SHA256 =
            "d4e9ba448369b9ac6cb179d16e19052c74763d0eca619599ecbe9529c9485ae8";

    private final Context context;
    private final Listener listener;

    static final class UpdateInfo {
        final boolean available;
        final String label;
        final String localVersion;
        final String currentVersion;
        final boolean mandatory;

        UpdateInfo(boolean available, String label, String localVersion, String currentVersion, boolean mandatory) {
            this.available = available;
            this.label = label;
            this.localVersion = localVersion;
            this.currentVersion = currentVersion;
            this.mandatory = mandatory;
        }
    }

    OnlineCtrUpdater(Context context, Listener listener) {
        this.context = context.getApplicationContext();
        this.listener = listener;
    }

    void checkAndDownload(LauncherSettings settings) throws Exception {
        checkAndDownloadGasmoxian();
    }

    UpdateInfo checkForUpdate(LauncherSettings settings) throws Exception {
        listener.log("Checking Gasmoxian updates...");
        String localVersion = readLocalVersion("gasmoxian_version");
        String currentVersion = currentGasmoxianVersion();
        listener.log("Local Gasmoxian version: " + localVersion);
        listener.log("Gasmoxian version: " + currentVersion);
        File patchFile = new File(new File(context.getFilesDir(), "patches"), "octr_gasmoxian.xdelta");
        boolean available = !currentVersion.equals(localVersion) || !hasVerifiedGasmoxianPatch(patchFile, currentVersion);
        return new UpdateInfo(available, "Gasmoxian patch", localVersion, currentVersion, available);
    }

    private void checkAndDownloadGasmoxian() throws Exception {
        listener.log("Checking Gasmoxian updates...");
        String localVersion = readLocalVersion("gasmoxian_version");
        String currentVersion = currentGasmoxianVersion();
        listener.log("Local Gasmoxian version: " + localVersion);
        listener.log("Gasmoxian version: " + currentVersion);

        File patchFile = new File(new File(context.getFilesDir(), "patches"), "octr_gasmoxian.xdelta");
        if (currentVersion.equals(localVersion) && hasVerifiedGasmoxianPatch(patchFile, currentVersion)) {
            listener.log("No Gasmoxian updates found...");
            return;
        }

        File patchDir = patchFile.getParentFile();
        if (patchDir != null && !patchDir.exists()) {
            patchDir.mkdirs();
        }

        listener.log("Downloading octr_gasmoxian.xdelta");
        downloadGasmoxianPatch(patchFile, currentVersion);
        writeLocalVersion("gasmoxian_version", currentVersion);
    }

    void ensurePatchFile(LauncherSettings settings) throws Exception {
        File patchFile = expectedPatchFile(settings);
        String localVersion = readLocalVersion("gasmoxian_version");
        final String currentVersion;
        try {
            // Always consult the maintained manifest before deciding that the
            // installed patch is current. The old early return could pin users
            // forever to 1.0.3 even after the official launcher published 1.0.4+.
            currentVersion = currentGasmoxianVersion();
        } catch (Exception networkError) {
            if (isPinnedPatchVersion(localVersion) && hasVerifiedGasmoxianPatch(patchFile, localVersion)) {
                listener.log("Gasmoxian manifest unavailable; using the previously verified offline patch");
                return;
            }
            throw networkError;
        }

        if (currentVersion.equals(localVersion) && hasVerifiedGasmoxianPatch(patchFile, currentVersion)) {
            listener.log("Installed Gasmoxian patch is current and verified");
            return;
        }

        File patchDir = patchFile.getParentFile();
        if (patchDir != null && !patchDir.exists()) {
            patchDir.mkdirs();
        }

        listener.log(patchFile.exists()
                ? "Refreshing outdated Gasmoxian protocol patch"
                : "Downloading missing octr_gasmoxian.xdelta");
        downloadGasmoxianPatch(patchFile, currentVersion);
        writeLocalVersion("gasmoxian_version", currentVersion);
    }

    private void downloadGasmoxianPatch(File destination, String version) throws Exception {
        File parent = destination.getParentFile();
        File candidate = new File(parent, destination.getName() + ".candidate");
        File backup = new File(parent, destination.getName() + ".previous");
        if (candidate.exists() && !candidate.delete()) {
            throw new IllegalStateException("Could not clear previous Gasmoxian patch candidate");
        }

        listener.log("Downloading Gasmoxian patch version " + version);
        download(URL_GASMOXIAN_XDELTA, candidate);
        boolean valid = candidate.isFile() && candidate.length() > 0;
        if (valid && isPinnedPatchVersion(version)) {
            valid = candidate.length() == GASMOXIAN_PATCH_SIZE_BYTES
                    && GASMOXIAN_PATCH_SHA256.equals(sha256(candidate));
        }
        if (!valid) {
            candidate.delete();
            throw new IllegalStateException("Downloaded Gasmoxian patch is empty or failed its version-specific integrity check");
        }

        if (backup.exists() && !backup.delete()) {
            candidate.delete();
            throw new IllegalStateException("Could not clear previous Gasmoxian patch backup");
        }
        boolean hadDestination = destination.exists();
        if (hadDestination && !destination.renameTo(backup)) {
            candidate.delete();
            throw new IllegalStateException("Could not preserve the previously installed Gasmoxian patch");
        }
        if (!candidate.renameTo(destination)) {
            if (hadDestination) {
                backup.renameTo(destination);
            }
            candidate.delete();
            throw new IllegalStateException("Could not install the verified Gasmoxian patch");
        }
        if (backup.exists()) {
            backup.delete();
        }
        listener.log(isPinnedPatchVersion(version)
                ? "Verified pinned Gasmoxian protocol-v3 patch SHA-256"
                : "Downloaded non-empty Gasmoxian patch from the official version manifest");
    }

    private boolean hasVerifiedGasmoxianPatch(File patchFile, String version) throws Exception {
        if (patchFile == null || !patchFile.isFile() || patchFile.length() <= 0) {
            return false;
        }
        if (!isPinnedPatchVersion(version)) {
            return true;
        }
        if (patchFile.length() != GASMOXIAN_PATCH_SIZE_BYTES) {
            return false;
        }
        boolean verified = GASMOXIAN_PATCH_SHA256.equals(sha256(patchFile));
        if (!verified) {
            listener.log("Installed Gasmoxian patch hash mismatch; it will be refreshed");
        }
        return verified;
    }

    private String sha256(File file) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[8192];
        try (InputStream input = new FileInputStream(file)) {
            int read;
            while ((read = input.read(buffer)) != -1) {
                digest.update(buffer, 0, read);
            }
        }
        StringBuilder hex = new StringBuilder(64);
        for (byte value : digest.digest()) {
            hex.append(String.format(Locale.US, "%02x", value & 0xff));
        }
        return hex.toString();
    }

    private String currentGasmoxianVersion() throws Exception {
        String manifest = fetchText(URL_GASMOXIAN_VERSION);
        String releaseVersion = new JSONObject(manifest)
                .getJSONObject("Versions")
                .getString("xdelta_version")
                .trim();
        if (releaseVersion.isEmpty()) {
            throw new IllegalStateException("Gasmoxian update server returned an empty version");
        }
        return versionMarker(releaseVersion);
    }

    private String versionMarker(String releaseVersion) {
        return GASMOXIAN_PINNED_VERSION.equals(releaseVersion)
                ? releaseVersion + "-" + GASMOXIAN_PATCH_REVISION
                : releaseVersion;
    }

    private boolean isPinnedPatchVersion(String version) {
        return version != null && (GASMOXIAN_PINNED_VERSION.equals(version)
                || versionMarker(GASMOXIAN_PINNED_VERSION).equals(version));
    }

    File expectedPatchedFile(LauncherSettings settings) {
        return new File(context.getFilesDir(), "CTR_Gasmoxian.bin");
    }

    File expectedPatchFile(LauncherSettings settings) {
        File patchDir = new File(context.getFilesDir(), "patches");
        return new File(patchDir, "octr_gasmoxian.xdelta");
    }

    private String readLocalVersion() {
        return readLocalVersion("version");
    }

    private String readLocalVersion(String fileName) {
        File versionFile = new File(context.getFilesDir(), fileName);
        if (!versionFile.exists()) {
            return "1";
        }
        try (InputStream in = versionFile.toURI().toURL().openStream()) {
            return readAll(in).trim();
        } catch (Exception ignored) {
            return "1";
        }
    }

    private void writeLocalVersion(String fileName, String version) throws Exception {
        File versionFile = new File(context.getFilesDir(), fileName);
        try (FileOutputStream out = new FileOutputStream(versionFile)) {
            out.write(version.getBytes(StandardCharsets.UTF_8));
        }
    }

    private String fetchText(String url) throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(15000);
        connection.setReadTimeout(30000);
        try (InputStream in = connection.getInputStream()) {
            return readAll(in);
        } finally {
            connection.disconnect();
        }
    }

    private static String readAll(InputStream inputStream) throws Exception {
        StringBuilder builder = new StringBuilder();
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(inputStream, StandardCharsets.UTF_8))) {
            String line;
            while ((line = reader.readLine()) != null) {
                builder.append(line).append('\n');
            }
        }
        return builder.toString();
    }

    private void download(String url, File destination) throws Exception {
        File parent = destination.getParentFile();
        if (parent != null && !parent.exists() && !parent.mkdirs()) {
            throw new IllegalStateException("Unable to create patch download directory");
        }
        File temporary = new File(parent, destination.getName() + ".download");
        File backup = new File(parent, destination.getName() + ".previous");
        if (temporary.exists() && !temporary.delete()) {
            throw new IllegalStateException("Could not clear previous temporary patch download");
        }

        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(15000);
        connection.setReadTimeout(60000);

        int total = connection.getContentLength();
        int downloaded = 0;
        byte[] buffer = new byte[8192];

        try {
            try (InputStream in = connection.getInputStream();
                 FileOutputStream out = new FileOutputStream(temporary)) {
                int read;
                while ((read = in.read(buffer)) != -1) {
                    out.write(buffer, 0, read);
                    downloaded += read;
                    if (total > 0) {
                        listener.progress(Math.min(100, (downloaded * 100) / total));
                    }
                }
            }
        } catch (Exception exception) {
            temporary.delete();
            throw exception;
        } finally {
            connection.disconnect();
        }

        if (!temporary.exists() || temporary.length() == 0) {
            temporary.delete();
            throw new IllegalStateException("Downloaded Gasmoxian patch is empty");
        }
        if (backup.exists() && !backup.delete()) {
            temporary.delete();
            throw new IllegalStateException("Could not clear previous patch backup");
        }
        boolean hadDestination = destination.exists();
        if (hadDestination && !destination.renameTo(backup)) {
            temporary.delete();
            throw new IllegalStateException("Could not preserve the previously installed patch");
        }
        if (!temporary.renameTo(destination)) {
            if (hadDestination) {
                backup.renameTo(destination);
            }
            temporary.delete();
            throw new IllegalStateException("Could not move the downloaded patch into place");
        }
        if (backup.exists()) {
            backup.delete();
        }
        listener.progress(0);
    }

    private void downloadOrCopyAsset(String url, String assetName, File destination) throws Exception {
        try {
            download(url, destination);
        } catch (Exception exception) {
            listener.log("Download failed, using bundled patch: " + destination.getName());
            copyAsset(assetName, destination);
            listener.progress(0);
        }
    }

    private void copyAsset(String assetName, File destination) throws Exception {
        File parent = destination.getParentFile();
        if (parent != null && !parent.exists()) {
            parent.mkdirs();
        }

        try (InputStream in = context.getAssets().open(assetName);
             FileOutputStream out = new FileOutputStream(destination)) {
            byte[] buffer = new byte[8192];
            int read;
            while ((read = in.read(buffer)) != -1) {
                out.write(buffer, 0, read);
            }
        }
    }
}
