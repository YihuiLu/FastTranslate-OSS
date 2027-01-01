package com.fasttranslate.mobile;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.PixelFormat;
import android.os.Handler;
import android.os.Looper;
import android.view.*;
import android.widget.*;
import static com.fasttranslate.mobile.Ui.*;

final class Overlay implements Session.Observer {
    private final WindowManager windows;
    private final SharedPreferences prefs;
    private final WindowManager.LayoutParams params;
    private final DragPanel root;
    private static final class DragPanel extends LinearLayout {
        DragPanel(Context context) {
            super(context);
            setOrientation(VERTICAL);
        }
        @Override public boolean performClick() { return super.performClick(); }
    }
    private final TextView source, translation;
    private TextView status;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable tick = new Runnable() {
        public void run() {
            status.setText(session.idleStatus.isEmpty() ? "⠿  " + Session.clock(session.elapsed()) : session.idleStatus);
            main.postDelayed(this, 500);
        }
    };
    private final Session session = Session.instance;
    private float downX, downY;
    private int x, y;

    Overlay(Context service, Runnable restore, Runnable stop) {
        prefs = Prefs.get(service);
        Ui ui = new Ui(service, true);
        windows = service.getSystemService(WindowManager.class);
        int width = service.getResources().getDisplayMetrics().widthPixels;
        params = new WindowManager.LayoutParams(Math.min(width - ui.dp(24), ui.dp(470)), WRAP,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.TOP | Gravity.START;
        params.x = ui.dp(12);
        params.y = ui.dp(92);
        root = new DragPanel(service);
        int alpha = Math.round(prefs.getInt("opacity", 92) * 2.55f);
        root.setBackground(ui.shape((alpha << 24) | 0x091024, 20));
        ui.pad(root, 16, 10);
        LinearLayout controls = ui.add(root, ui.box(false), MATCH, WRAP, 0);
        status = ui.add(controls, ui.label("", 13, 0xff73edcd, true), 0, 46, 1);
        status.setContentDescription("拖动悬浮字幕");
        ui.add(controls, ui.tool(R.drawable.expand, "返回同传", WHITE, 0, restore), 46, 46, 0);
        ui.add(controls, ui.button("结束同传", R.drawable.stop, WHITE, 0xffd3374c, stop), WRAP, 39, 0);
        source = ui.add(root, ui.label("", 15, ui.muted, false), MATCH, WRAP, 0);
        source.setMaxLines(2);
        translation = ui.add(root, ui.label("", prefs.getInt("size", 21), WHITE, true), MATCH, WRAP, 0);
        translation.setMaxLines(5);
        ui.pad(translation, 0, 6);
        root.setOnTouchListener((v, e) -> {
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN -> {
                    downX = e.getRawX();
                    downY = e.getRawY();
                    x = params.x;
                    y = params.y;
                }
                case MotionEvent.ACTION_MOVE -> {
                    var screen = service.getResources().getDisplayMetrics();
                    params.x = Math.max(0, Math.min(screen.widthPixels - root.getWidth(), x + Math.round(e.getRawX() - downX)));
                    params.y = Math.max(0, Math.min(screen.heightPixels - root.getHeight() - ui.dp(60), y + Math.round(e.getRawY() - downY)));
                    windows.updateViewLayout(root, params);
                }
                case MotionEvent.ACTION_UP -> v.performClick();
            }
            return true;
        });
        windows.addView(root, params);
        session.watch(this);
        tick.run();
        changed();
    }

    @Override public void changed() {
        root.setKeepScreenOn(session.keepScreenOn(prefs.getBoolean(Prefs.KEEP_SCREEN_ON, true)));
        Line last = null;
        for (Line line : session.lines.values()) last = line;
        source.setText(last == null ? "" : last.original());
        int mode = prefs.getInt("mode", 0);
        source.setVisibility(last != null && mode != 2 ? View.VISIBLE : View.GONE);
        translation.setVisibility(last == null || mode != 1 ? View.VISIBLE : View.GONE);
        translation.setText(last == null ? session.status : !last.translation().isEmpty()
                ? last.translation() : last.complete() ? last.heading() : "…");
    }
    @Override public void meter(float level) { }
    void close() {
        session.remove(this);
        main.removeCallbacks(tick);
        root.setKeepScreenOn(false);
        windows.removeView(root);
    }
}
