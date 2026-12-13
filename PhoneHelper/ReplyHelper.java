package airdoxx;

import android.app.KeyguardManager;
import android.app.Notification;
import android.app.RemoteInput;
import android.content.ComponentName;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.os.Looper;
import android.os.Handler;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;

/**
 * Lets the Mac answer phone notifications. Started over adb with app_process (like the scrcpy
 * server), so nothing is installed, and it ends when the Mac closes its input.
 *
 * One message per line; keys, chats and text are Base64 (UTF-8), "-" when empty.
 *   to the Mac:  AD1 READY | AD1 CAN key when chat | AD1 GONE key | AD1 OK id | AD1 ERR id reason
 *                | AD1 UNAVAILABLE reason
 *   to the phone: REPLY id key chat text
 * Message text is never printed or stored.
 */
public final class ReplyHelper extends NotificationListenerService {
    private static final String SHELL = "com.android.shell";

    private static final class Entry {
        String chat;
        Notification.Action action;
        RemoteInput input;
    }

    private final Context context;
    private final Map<String, Entry> entries = new HashMap<>();

    private ReplyHelper(Context context) { this.context = context; }

    public static void main(String[] args) {
        try {
            Looper.prepareMainLooper();
            Class<?> thread = Class.forName("android.app.ActivityThread");
            Object main = thread.getMethod("systemMain").invoke(null);
            Context context = new ContextWrapper((Context) thread.getMethod("getSystemContext").invoke(main)) {
                @Override public String getPackageName() { return SHELL; }
                @Override public String getOpPackageName() { return SHELL; }
            };
            ReplyHelper helper = new ReplyHelper(context);
            // Hidden API: the only way to get reply actions without an installed app.
            NotificationListenerService.class
                .getMethod("registerAsSystemService", Context.class, ComponentName.class, int.class)
                .invoke(helper, context, new ComponentName(SHELL, "AirDoxxReplies"), 0);
            Handler handler = new Handler(Looper.getMainLooper());
            new Thread(() -> helper.readCommands(handler)).start();
            Looper.loop();
        } catch (Throwable t) {
            Throwable cause = t.getCause() != null ? t.getCause() : t;
            say("UNAVAILABLE " + cause.getClass().getSimpleName());
            System.exit(1);
        }
    }

    // MARK: Notifications (main thread)

    @Override public void onListenerConnected() {
        StatusBarNotification[] active = getActiveNotifications();
        if (active != null) for (StatusBarNotification n : active) update(n);
        say("READY");
    }

    @Override public void onNotificationPosted(StatusBarNotification n) { update(n); }

    @Override public void onNotificationRemoved(StatusBarNotification n) { forget(n.getKey()); }

    private void update(StatusBarNotification sbn) {
        Notification n = sbn.getNotification();
        Entry entry = findReply(n);
        if (entry == null) { forget(sbn.getKey()); return; }
        entry.chat = chat(n);
        entries.put(sbn.getKey(), entry);
        say("CAN " + encode(sbn.getKey()) + " " + n.when + " " + encode(entry.chat));
    }

    private void forget(String key) {
        if (entries.remove(key) != null) say("GONE " + encode(key));
    }

    /** The app's own Reply action, preferring the one it marked as such. */
    private static Entry findReply(Notification n) {
        Entry found = null;
        if (n.actions == null) return null;
        for (Notification.Action action : n.actions) {
            if (action.actionIntent == null || action.getRemoteInputs() == null) continue;
            if (Build.VERSION.SDK_INT >= 29 && action.isContextual()) continue;
            // Would open the app on the phone instead of sending.
            if (Build.VERSION.SDK_INT >= 31 && action.actionIntent.isActivity()) continue;
            for (RemoteInput input : action.getRemoteInputs()) {
                if (!input.getAllowFreeFormInput()) continue;
                boolean marked = Build.VERSION.SDK_INT >= 28
                    && action.getSemanticAction() == Notification.Action.SEMANTIC_ACTION_REPLY;
                if (found == null || marked) {
                    found = new Entry();
                    found.action = action;
                    found.input = input;
                }
                if (marked) return found;
                break;
            }
        }
        return found;
    }

    /** Identifies the conversation, because some apps reuse one notification for several chats. */
    private static String chat(Notification n) {
        if (Build.VERSION.SDK_INT >= 26 && n.getShortcutId() != null) return n.getShortcutId();
        CharSequence title = n.extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE);
        if (title == null) title = n.extras.getCharSequence(Notification.EXTRA_TITLE);
        return title == null ? "" : title.toString();
    }

    // MARK: Commands from the Mac

    private void readCommands(Handler handler) {
        try (BufferedReader in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
            for (String line; (line = in.readLine()) != null; ) {
                String[] p = line.trim().split(" ");
                if (p.length == 5 && p[0].equals("REPLY")) handler.post(() -> reply(p[1], p[2], p[3], p[4]));
            }
        } catch (Exception ignored) { }
        handler.post(() -> {   // the Mac disconnected
            try {
                NotificationListenerService.class.getMethod("unregisterAsSystemService").invoke(this);
            } catch (Exception ignored) { }
            System.exit(0);
        });
    }

    private void reply(String id, String key, String chat, String text) {
        try {
            Entry entry = entries.get(decode(key));
            if (entry == null) { say("ERR " + id + " GONE"); return; }
            if (!entry.chat.equals(decode(chat))) { say("ERR " + id + " CHANGED"); return; }
            if (Build.VERSION.SDK_INT >= 31 && entry.action.isAuthenticationRequired()
                && context.getSystemService(KeyguardManager.class).isDeviceLocked()) {
                say("ERR " + id + " LOCKED");
                return;
            }
            Intent intent = new Intent();
            Bundle results = new Bundle();
            results.putCharSequence(entry.input.getResultKey(), decode(text));
            RemoteInput.addResultsToIntent(new RemoteInput[] {entry.input}, intent, results);
            if (Build.VERSION.SDK_INT >= 28) RemoteInput.setResultsSource(intent, RemoteInput.SOURCE_FREE_FORM_INPUT);
            entry.action.actionIntent.send(context, 0, intent);
            say("OK " + id);
        } catch (Throwable t) {
            say("ERR " + id + " " + t.getClass().getSimpleName());
        }
    }

    private static void say(String message) {
        synchronized (System.out) {
            System.out.println("AD1 " + message);
            System.out.flush();
        }
    }

    private static String encode(String s) {
        return s.isEmpty() ? "-" : Base64.getEncoder().encodeToString(s.getBytes(StandardCharsets.UTF_8));
    }

    private static String decode(String s) {
        return s.equals("-") ? "" : new String(Base64.getDecoder().decode(s), StandardCharsets.UTF_8);
    }
}
