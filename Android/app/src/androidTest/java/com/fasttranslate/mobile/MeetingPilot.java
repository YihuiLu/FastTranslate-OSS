package com.fasttranslate.mobile;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.TrafficStats;
import android.os.Build;
import android.os.Bundle;
import android.os.Process;
import android.os.Debug;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;
import java.util.concurrent.atomic.AtomicBoolean;

public final class MeetingPilot extends Instrumentation {
    private final Session session = Session.instance;
    private String phase;
    private long seconds;
    private long period;

    @Override public void onCreate(Bundle args) {
        phase = args.getString("phase", "");
        seconds = Long.parseLong(args.getString("seconds", "1800"));
        period = Long.parseLong(args.getString("period", "500"));
        start();
    }

    private static void check(boolean success, String reason) {
        if (!success) throw new AssertionError(reason);
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Context context = getTargetContext();
            check(BuildConfig.DEBUG && "ranchu".equals(Build.HARDWARE), "requires an Android Studio emulator");
            check(!Prefs.credentials(context).configured() && !Prefs.custom(Prefs.get(context)), "configured");
            Records records = Records.get(context);
            if (!phase.equals("restore")) check(records.list().isEmpty(), "nonempty");
            switch (phase) {
                case "demo" -> demo(context, records, result);
                case "providers" -> ProviderPilot.verify(context);
                case "stream" -> new SyntheticStream().verify(this, context, records);
                case "seed" -> seed(context);
                case "restore" -> restore(records);
                case "late" -> late(context, records);
                case "meeting" -> runMeeting(context, records, result);
                default -> throw new AssertionError("unsupported phase");
            }
            result.putString("pilot", "PASS");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("pilot", "FAIL");
            result.putString("reason", error instanceof AssertionError ? error.getMessage() : error.getClass().getName());
            finish(Activity.RESULT_CANCELED, result);
        }
    }

    private AccessibilityNodeInfo find(String text) throws InterruptedException {
        long end = SystemClock.elapsedRealtime() + 10_000;
        while (SystemClock.elapsedRealtime() < end) {
            var root = getUiAutomation().getRootInActiveWindow();
            if (root != null && getTargetContext().getPackageName().contentEquals(root.getPackageName())) {
                for (var node : root.findAccessibilityNodeInfosByText(text)) {
                    if (node.isVisibleToUser() && text.contentEquals(node.getText())) return node;
                }
            }
            Thread.sleep(100);
        }
        throw new AssertionError("missing " + text);
    }

    private void demo(Context context, Records records, Bundle result) throws InterruptedException {
        long before = TrafficStats.getUidTxBytes(Process.myUid());
        startActivitySync(new Intent(context, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        check(find("先体验离线示例").performAction(AccessibilityNodeInfo.ACTION_CLICK), "open demo");
        find("周五之前能再测一次吗？");
        check(find("下一句").performAction(AccessibilityNodeInfo.ACTION_CLICK), "advance demo");
        find("电池续航怎么样？");
        long after = TrafficStats.getUidTxBytes(Process.myUid());
        check(before == after, "unexpected network traffic");
        result.putLong("txBytes", before < 0 ? -1 : after - before);
        check(!session.active && records.list().isEmpty(), "demo side effects");
        check(context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO)
                == PackageManager.PERMISSION_DENIED, "microphone permission");
    }

    private static Line sample(int n) {
        return new Line("英语 → 中文", "Sample " + n, "测试 " + n, true);
    }

    private static void verifyAndClear(Records records, int count) {
        StringBuilder expected = new StringBuilder();
        for (int n = 0; n < count; ++n) {
            expected.append("Sample ").append(n).append("\n测试 ").append(n).append("\n\n");
        }
        var meetings = records.list();
        check(meetings.size() == 1 && meetings.get(0).count() == count, "row count");
        long id = meetings.get(0).id();
        check(records.text(id).equals(expected.toString().trim()), "transcript order");
        records.delete(id);
    }

    private void seed(Context context) {
        runOnMainSync(() -> {
            session.begin("Synthetic interruption", true);
            for (int n = 0; n < 120; ++n) session.update(context, "sample" + n, sample(n));
            session.update(context, "unfinished", new Line("英语 → 中文", "unfinished", "", false));
        });
        // Stop only this disposable debug process before any graceful shutdown. / 只中断本次临时调试进程，不做正常收尾。
        Bundle status = new Bundle();
        status.putString("seed", "READY");
        sendStatus(1, status);
        Process.killProcess(Process.myPid());
    }

    private void restore(Records records) {
        check(session.meeting == 0, "process did not restart");
        verifyAndClear(records, 120);
    }

    private void late(Context context, Records records) {
        runOnMainSync(() -> {
            session.begin("Synthetic late final", false);
            session.update(context, "sample0", new Line("英语 → 中文", "Sample 0", "", false));
            for (int n = 1; n < 120; ++n) session.update(context, "sample" + n, sample(n));
            session.update(context, "sample0", sample(0));
        });
        verifyAndClear(records, 120);
        check(session.lines.size() == 80 && !session.lines.containsKey("sample0")
                && session.lines.containsKey("sample40"), "late row displaced live text");
    }

    private void runMeeting(Context context, Records records, Bundle result) throws Exception {
        check(seconds >= 10 && seconds <= 14400 && period >= 100 && period <= 2000, "parameters");
        MainActivity activity = (MainActivity)startActivitySync(new Intent(context, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        waitForIdleSync();
        runOnMainSync(() -> session.begin("Synthetic meeting", true));
        long meeting = session.meeting;
        long start = SystemClock.elapsedRealtime();
        long nextReport = 0, maxBatchMs = 0;
        ReconnectPolicy reconnect = new ReconnectPolicy();
        reconnect.ready(start);
        long disconnectAt = 60_000;
        int reconnects = 0;
        int pairs = (int)((seconds * 1000 + period - 1) / period);
        StringBuilder expected = new StringBuilder();
        AtomicBoolean invalid = new AtomicBoolean();
        AtomicBoolean lostFocus = new AtomicBoolean();

        for (int pair = 0; pair < pairs; ++pair) {
            long now = SystemClock.elapsedRealtime();
            if (now - start >= disconnectAt) {
                long delay = reconnect.nextDelay(now);
                check(delay == 1000, "retry budget");
                Thread.sleep(delay);
                reconnect.ready(SystemClock.elapsedRealtime());
                ++reconnects;
                disconnectAt += 60_000;
            }
            int n = 2 * pair;
            long begin = SystemClock.elapsedRealtime();
            // Deliver the second translation first. / 先返回第二句的译文。
            runOnMainSync(() -> {
                session.update(context, "a" + n, new Line("英语 → 中文", "Sample " + n, "", false));
                session.update(context, "b" + n, new Line("中文 → 英语", "测试 " + (n+1), "", false));
                session.update(context, "b" + n, new Line("中文 → 英语", "测试 " + (n+1), "Sample " + (n+1), true));
                session.update(context, "a" + n, new Line("英语 → 中文", "Sample " + n, "测试 " + n, true));
                if (session.lines.size() != Math.min(n + 2, 80) || session.times.size() != session.lines.size()
                        || !session.active || session.meeting != meeting) invalid.set(true);
                if (!activity.hasWindowFocus()) lostFocus.set(true);
            });
            expected.append("Sample ").append(n).append("\n测试 ").append(n)
                    .append("\n\n测试 ").append(n+1).append("\nSample ").append(n+1).append("\n\n");
            maxBatchMs = Math.max(maxBatchMs, SystemClock.elapsedRealtime() - begin);
            if (now - start >= nextReport || pair == pairs - 1) {
                Bundle report = new Bundle();
                Runtime runtime = Runtime.getRuntime();
                report.putLong("elapsedMs", now - start);
                report.putInt("rows", n + 2);
                report.putLong("heapKiB", (runtime.totalMemory() - runtime.freeMemory()) / 1024);
                report.putLong("pssKiB", Debug.getPss());
                report.putLong("maxBatchMs", maxBatchMs);
                report.putInt("reconnects", reconnects);
                report.putBoolean("outOfBounds", invalid.get());
                report.putBoolean("lostFocus", lostFocus.get());
                sendStatus(1, report);
                nextReport += 60_000;
            }
            long remaining = start + (pair + 1) * period - SystemClock.elapsedRealtime();
            if (remaining > 0) Thread.sleep(remaining);
        }
        find("Sample " + (pairs * 2 - 1));
        runOnMainSync(() -> session.end("已结束"));
        result.putLong("elapsedMs", SystemClock.elapsedRealtime() - start);
        result.putInt("rows", pairs * 2);
        result.putInt("reconnects", reconnects);
        result.putBoolean("lostFocus", lostFocus.get());
        check(!invalid.get(), "live session state");
        check(records.list().size() == 1 && records.list().get(0).count() == pairs * 2, "row count");
        check(records.text(meeting).equals(expected.toString().trim()), "transcript");
        records.delete(meeting);
        check(records.list().isEmpty(), "clean");
    }
}
