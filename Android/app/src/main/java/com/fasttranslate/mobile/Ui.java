package com.fasttranslate.mobile;

import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.*;
import android.view.*;
import android.widget.*;

class Ui {
    static final int MATCH = -1, WRAP = -2;
    static final int WHITE = 0xFFFFFFFF, PRIMARY = 0xFF2459E1;
    final Context context;
    final boolean dark;
    final int page, card, ink, muted, accent, tint, line, subtle, error;
    Ui(Context context, boolean dark) {
        this.context = context;
        this.dark = dark;
        page = dark ? 0xff0E1422 : 0xffF1F4F9;
        card = dark ? 0xff171F31 : WHITE;
        ink = dark ? 0xfff6faf9 : 0xff101F3C;
        muted = dark ? 0xffB7C5DA : 0xff596B86;
        accent = dark ? 0xffA3BDFF : 0xff2659DC;
        tint = dark ? 0xff233656 : 0xffEAF1FF;
        line = dark ? 0xff30405E : 0xffDEE6F3;
        error = dark ? 0xFFFFADBA : 0xFFAD2643;
        subtle = dark ? 0xff202E46 : 0xffF4F7FB;
    }
    static android.text.TextWatcher onEdit(Runnable update) {
        return new android.text.TextWatcher() {
            public void beforeTextChanged(CharSequence s, int start, int count, int after) { }
            public void onTextChanged(CharSequence s, int start, int before, int count) { }
            public void afterTextChanged(android.text.Editable s) { update.run(); }
        };
    }
    int dp(float n) { return Math.round(n * context.getResources().getDisplayMetrics().density); }
    GradientDrawable shape(int color, float radius) {
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(color);
        bg.setCornerRadius(dp(radius));
        return bg;
    }
    LinearLayout box(boolean vertical) {
        LinearLayout view = new LinearLayout(context);
        view.setOrientation(vertical ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL);
        view.setGravity(Gravity.CENTER_VERTICAL);
        return view;
    }
    <T extends View> T add(LinearLayout parent, T view, int width, int height, float weight) {
        parent.addView(view, new LinearLayout.LayoutParams(width > 0 ? dp(width) : width,
                height > 0 ? dp(height) : height, weight));
        return view;
    }
    void gap(LinearLayout parent, int size) {
        add(parent, new Space(context), size, size, 0);
    }
    void pad(View view, int horizontal, int vertical) {
        view.setPadding(dp(horizontal), dp(vertical), dp(horizontal), dp(vertical));
    }
    TextView label(String text, float size, int color, boolean bold) {
        TextView view = new TextView(context);
        view.setText(text);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setGravity(Gravity.CENTER_VERTICAL);
        view.setIncludeFontPadding(false);
        if (bold) view.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return view;
    }
    Drawable icon(int id, int color, int size) {
        Drawable drawable = context.getDrawable(id).mutate();
        drawable.setTint(color);
        drawable.setBounds(0, 0, dp(size), dp(size));
        return drawable;
    }
    void action(View view, int bg, int radius, Runnable click) {
        view.setBackground(new RippleDrawable(android.content.res.ColorStateList.valueOf(0x22335CDB),
                shape(bg, radius), shape(WHITE, radius)));
        view.setOnClickListener(v -> click.run());
        view.setFocusable(true);
    }
    TextView button(String title, int symbol, int color, int bg, Runnable click) {
        TextView view = label(title, 15, color, true);
        view.setGravity(Gravity.CENTER);
        if (symbol != 0) {
            view.setCompoundDrawables(icon(symbol, color, 20), null, null, null);
            view.setCompoundDrawablePadding(dp(7));
        }
        pad(view, 10, 0);
        action(view, bg, 16, click);
        return view;
    }
    ImageView tool(int symbol, String title, int color, int bg, Runnable click) {
        ImageView image = new ImageView(context);
        image.setImageDrawable(icon(symbol, color, 22));
        image.setScaleType(ImageView.ScaleType.CENTER);
        image.setContentDescription(title);
        action(image, bg, 30, click);
        return image;
    }
    void divider(LinearLayout parent) {
        View v = add(parent, new View(context), MATCH, 1, 0);
        v.setBackgroundColor(line);
    }

    static final class Wave extends View {
        private final Paint bars = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float[] history = new float[39];
        private boolean live;

        Wave(Context context) {
            super(context);
            bars.setStrokeCap(Paint.Cap.ROUND);
        }
        void update(boolean active, float level) {
            live = active;
            System.arraycopy(history, 1, history, 0, history.length - 1);
            history[history.length - 1] = level;
            invalidate();
        }
        @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
            bars.setShader(new LinearGradient(0, 0, w, 0, new int[]{0xff718ff0, 0xff2659dc, 0xff3176ec, 0xff0fa991, 0xff6ae6ce},
                    null, Shader.TileMode.CLAMP));
        }
        @Override protected void onDraw(Canvas canvas) {
            float step = getWidth() / (float) history.length;
            bars.setStrokeWidth(Math.min(step * .58f, getHeight() / 5f));
            for (int i = 0; i < history.length; i++) {
                double x = (i - 19) / 19.0;
                double shape = Math.exp(-Math.pow((x + .28) * 3.7, 2)) + .76 * Math.exp(-Math.pow((x - .38) * 4.6, 2));
                double volume = live ? history[i] : shape * (.28 + .7 * Math.abs(Math.cos(i * 1.78)));
                float height = (float) (volume * getHeight() * .44);
                canvas.drawLine((i + .5f) * step, getHeight()/2f - height,
                        (i + .5f) * step, getHeight()/2f + height, bars);
            }
        }
    }
}
