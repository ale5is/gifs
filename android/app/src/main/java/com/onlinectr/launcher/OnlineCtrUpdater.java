package com.onlinectr.launcher;

import android.content.Context;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

final class OnlineCtrUpdater {
    interface Listener {
        void log(String text);
        void progress(int value);
    }

    private static final String URL_GASMOXIAN_XDELTA = "https://github.com/kkv0n/Penguin-MODSK/releases/download/Patch/octr_gasmoxian.xdelta";
    private static final String URL_GASMOXIAN_VERSION = "https://raw.githubusercontent.com/kkv0n/onlinectr-1015Launcher/main/update.txt";

    private final Context context;
    private final Listener listener;

    static final class UpdateInfo {
        final boolean available;
        final String label;
        final String localVersion;
        final String currentVersion;

        UpdateInfo(boolean available, String label, String localVersion, String currentVersion) {
            this.available = available;
            this.label = label;
            this.localVersion = localVersion;
            this.currentVersion = currentVersion;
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
        String currentVersion = fetchText(URL_GASMOXIAN_VERSION).trim();
        listener.log("Local Gasmoxian version: " + localVersion);
        listener.log("Gasmoxian version: " + currentVersion);
        File patchFile = new File(new File(context.getFilesDir(), "patches"), "octr_gasmoxian.xdelta");
        return new UpdateInfo(!currentVersion.equals(localVersion) || !patchFile.exists(),
                "Gasmoxian", localVersion, currentVersion);
    }

    private void checkAndDownloadGasmoxian() throws Exception {
        listener.log("Checking Gasmoxian updates...");
        String localVersion = readLocalVersion("gasmoxian_version");
        String currentVersion = fetchText(URL_GASMOXIAN_VERSION).trim();
        listener.log("Local Gasmoxian version: " + localVersion);
        listener.log("Gasmoxian version: " + currentVersion);

        File patchFile = new File(new File(context.getFilesDir(), "patches"), "octr_gasmoxian.xdelta");
        if (currentVersion.equals(localVersion) && patchFile.exists()) {
            listener.log("No Gasmoxian updates found...");
            return;
        }

        File patchDir = patchFile.getParentFile();
        if (patchDir != null && !patchDir.exists()) {
            patchDir.mkdirs();
        }

        listener.log("Downloading octr_gasmoxian.xdelta");
        download(URL_GASMOXIAN_XDELTA, patchFile);
        writeLocalVersion("gasmoxian_version", currentVersion);
    }

    void ensurePatchFile(LauncherSettings settings) throws Exception {
        File patchFile = expectedPatchFile(settings);
        if (patchFile.exists()) {
            return;
        }

        File patchDir = patchFile.getParentFile();
        if (patchDir != null && !patchDir.exists()) {
            patchDir.mkdirs();
        }

        listener.log("Downloading missing octr_gasmoxian.xdelta");
        download(URL_GASMOXIAN_XDELTA, patchFile);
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
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(15000);
        connection.setReadTimeout(60000);

        int total = connection.getContentLength();
        int downloaded = 0;
        byte[] buffer = new byte[8192];

        try (InputStream in = connection.getInputStream();
             FileOutputStream out = new FileOutputStream(destination)) {
            int read;
            while ((read = in.read(buffer)) != -1) {
                out.write(buffer, 0, read);
                downloaded += read;
                if (total > 0) {
                    listener.progress(Math.min(100, (downloaded * 100) / total));
                }
            }
        } finally {
            connection.disconnect();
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
