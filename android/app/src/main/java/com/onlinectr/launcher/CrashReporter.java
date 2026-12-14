package com.onlinectr.launcher;

import android.content.Context;

import java.io.File;
import java.io.FileOutputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;

public final class CrashReporter {
    private static final String CRASH_FILE = "last-crash.txt";
    private static final String LOG_FILE = "Gasmoxian-last-log.txt";
    private static boolean installed;

    private CrashReporter() {
    }

    public static void install(Context context) {
        if (installed) {
            return;
        }
        installed = true;

        Context appContext = context.getApplicationContext();
        Thread.UncaughtExceptionHandler previous = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((thread, throwable) -> {
            writeCrash(appContext, thread, throwable);
            if (previous != null) {
                previous.uncaughtException(thread, throwable);
            }
        });
    }

    public static String readAndClear(Context context) {
        String text = readCrash(context);
        File file = new File(context.getFilesDir(), CRASH_FILE);
        if (file.exists() && !file.delete()) {
            file.deleteOnExit();
        }
        return text;
    }

    public static String readCrash(Context context) {
        File file = new File(context.getFilesDir(), CRASH_FILE);
        if (!file.exists()) {
            return "";
        }

        try {
            byte[] bytes = java.nio.file.Files.readAllBytes(file.toPath());
            return new String(bytes, StandardCharsets.UTF_8);
        } catch (Exception ignored) {
            return "";
        }
    }

    public static String readLog(Context context) {
        File file = new File(context.getFilesDir(), LOG_FILE);
        if (!file.exists()) {
            return "";
        }
        try {
            return new String(java.nio.file.Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8);
        } catch (Exception ignored) {
            return "";
        }
    }

    public static void clearLog(Context context) {
        File file = new File(context.getFilesDir(), LOG_FILE);
        if (file.exists() && !file.delete()) {
            try (FileOutputStream out = new FileOutputStream(file, false)) {
                out.write(new byte[0]);
            } catch (Exception ignored) {
            }
        }
    }

    public static synchronized void appendLog(Context context, String text) {
        if (text == null || text.isEmpty()) {
            return;
        }
        File file = new File(context.getFilesDir(), LOG_FILE);
        try {
            String existing = file.exists()
                    ? new String(java.nio.file.Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8)
                    : "";
            existing = existing.replace(text, "");
            try (FileOutputStream out = new FileOutputStream(file, false)) {
                out.write((existing + text).getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception ignored) {
        }
    }

    private static void writeCrash(Context context, Thread thread, Throwable throwable) {
        File file = new File(context.getFilesDir(), CRASH_FILE);
        try (FileOutputStream out = new FileOutputStream(file)) {
            StringWriter stack = new StringWriter();
            throwable.printStackTrace(new PrintWriter(stack));
            String text = "Thread: " + thread.getName() + "\n" + stack;
            out.write(text.getBytes(StandardCharsets.UTF_8));
            appendLog(context, "[!] Previous crash captured:\n" + text + "\n");
        } catch (Exception ignored) {
        }
    }
}
