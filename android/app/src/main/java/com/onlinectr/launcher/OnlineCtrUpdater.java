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
    private static final String GASMOXIAN_RELEASE_VERSION = "1.0.3";
    // Gasmox-Launcher is the maintained updater manifest. Its xdelta_version
    // is paired with the protocol-v3 asset published by Penguin-MODSK.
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
        boolean available = !currentVersion.equals(localVersion) || !hasVerifiedGasmoxianPatch(patchFile);
        return new UpdateInfo(available, "Gasmoxian protocol v3", localVersion, currentVersion, available);
    }

    private void checkAndDownloadGasmoxian() throws Exception {
        listener.log("Checking Gasmoxian updates...");
        String localVersion = readLocalVersion("gasmoxian_version");
        String currentVersion = currentGasmoxianVersion();
        listener.log("Local Gasmoxian version: " + localVersion);
        listener.log("Gasmoxian version: " + currentVersion);

        File patchFile = new File(new File(context.getFilesDir(), "patches"), "octr_gasmoxian.xdelta");
        if (currentVersion.equals(localVersion) && hasVerifiedGasmoxianPatch(patchFile)) {
            listener.log("No Gasmoxian updates found...");
            return;
        }

        File patchDir = patchFile.getParentFile();
        if (patchDir != null && !patchDir.exists()) {
            patchDir.mkdirs();
        }

        listener.log("Downloading octr_gasmoxian.xdelta");
        downloadGasmoxianPatch(patchFile);
        writeLocalVersion("gasmoxian_version", currentVersion);
    }

    void ensurePatchFile(LauncherSettings settings) throws Exception {
        File patchFile = expectedPatchFile(settings);
        String localVersion = readLocalVersion("gasmoxian_version");
        // Preserve offline launch for users who already have this exact
        // protocol-v3 asset installed. Only require the network when migrating
        // an older marker or when the patch file is missing.
        String installedProtocolV3Marker = GASMOXIAN_RELEASE_VERSION + "-" + GASMOXIAN_PATCH_REVISION;
        if (installedProtocolV3Marker.equals(localVersion) && hasVerifiedGasmoxianPatch(patchFile)) {
            listener.log("Installed Gasmoxian protocol-v3 patch SHA-256 verified");
            return;
        }

        String currentVersion = currentGasmoxianVersion();
        if (currentVersion.equals(localVersion) && hasVerifiedGasmoxianPatch(patchFile)) {
            return;
        }

        File patchDir = patchFile.getParentFile();
        if (patchDir != null && !patchDir.exists()) {
            patchDir.mkdirs();
        }

        listener.log(patchFile.exists()
                ? "Refreshing outdated Gasmoxian protocol patch"
                : "Downloading missing octr_gasmoxian.xdelta");
        downloadGasmoxianPatch(patchFile);
        writeLocalVersion("gasmoxian_version", currentVersion);
    }

    private void downloadGasmoxianPatch(File destination) throws Exception {
        File parent = destination.getParentFile();
        File candidate = new File(parent, destination.getName() + ".candidate");
        File backup = new File(parent, destination.getName() + ".previous");
        if (candidate.exists() && !candidate.delete()) {
            throw new IllegalStateException("Could not clear previous Gasmoxian patch candidate");
        }

        listener.log("Downloading verified Gasmoxian protocol-v3 patch");
        download(URL_GASMOXIAN_XDELTA, candidate);
        if (!candidate.exists() || candidate.length() != GASMOXIAN_PATCH_SIZE_BYTES
                || !GASMOXIAN_PATCH_SHA256.equals(sha256(candidate))) {
            candidate.delete();
            throw new IllegalStateException("Downloaded Gasmoxian patch does not match the verified protocol-v3 asset");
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
        listener.log("Verified Gasmoxian protocol-v3 patch SHA-256");
    }

    private boolean hasVerifiedGasmoxianPatch(File patchFile) throws Exception {
        if (patchFile == null || !patchFile.isFile() || patchFile.length() != GASMOXIAN_PATCH_SIZE_BYTES) {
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
        return releaseVersion + "-" + GASMOXIAN_PATCH_REVISION;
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
