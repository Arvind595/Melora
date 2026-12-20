package com.arvind595.melora;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.graphics.drawable.Drawable;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;

final class Design {
    static final int BG = 0xff101014, PANEL = 0xff1b1b24, RAISED = 0xff242432;
    static final int LINE = 0xff363546, TEXT = 0xfffaf8ff, MUTED = 0xffb6b4c4;
    static final int ACCENT = 0xffd1beff, ON_ACCENT = 0xff271840, PINK = 0xffffa9cc;
    static final int[] COLORS = {0xffcbb2ff, 0xffffa9cc, 0xff8be3d0, 0xfff6c884, 0xffa8caff};
    final Context context;
    final float density;

    Design(Context context) {
        this.context = context;
        density = context.getResources().getDisplayMetrics().density;
    }

    int dp(float value) { return Math.round(value * density); }

    LinearLayout column() {
        LinearLayout view = new LinearLayout(context);
        view.setOrientation(LinearLayout.VERTICAL);
        return view;
    }

    LinearLayout row() {
        LinearLayout view = new LinearLayout(context);
        view.setOrientation(LinearLayout.HORIZONTAL);
        view.setGravity(Gravity.CENTER_VERTICAL);
        return view;
    }

    TextView text(String value, float size, int color, boolean bold) {
        TextView view = new TextView(context);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setIncludeFontPadding(false);
        if (bold) view.setTypeface(Typeface.create("sans-serif", Typeface.BOLD));
        return view;
    }

    TextView single(String value, float size, int color, boolean bold) {
        TextView view = text(value, size, color, bold);
        view.setSingleLine();
        view.setEllipsize(TextUtils.TruncateAt.END);
        return view;
    }

    GradientDrawable shape(int color, int radius) {
        GradientDrawable background = new GradientDrawable();
        background.setColor(color);
        background.setCornerRadius(dp(radius));
        return background;
    }

    Drawable ripple(int color, int radius) {
        return new RippleDrawable(ColorStateList.valueOf(0x27ffffff),
                shape(color, radius), shape(Color.WHITE, radius));
    }

    TextView action(String label, boolean primary, Runnable run) {
        TextView view = text(label, 14, primary ? ON_ACCENT : TEXT, true);
        view.setMinHeight(dp(48));
        view.setGravity(Gravity.CENTER);
        view.setPadding(dp(14), dp(7), dp(14), dp(7));
        view.setBackground(ripple(primary ? ACCENT : RAISED, 15));
        view.setOnClickListener(ignored -> run.run());
        return view;
    }

    TextView icon(String icon, String description, Runnable run) {
        TextView view = text(icon, 22, ACCENT, true);
        view.setContentDescription(description);
        view.setGravity(Gravity.CENTER);
        view.setMinWidth(dp(48));
        view.setMinHeight(dp(48));
        view.setBackground(ripple(PANEL, 15));
        view.setOnClickListener(ignored -> run.run());
        return view;
    }

    void space(LinearLayout target, int height) {
        target.addView(new View(context), new LinearLayout.LayoutParams(1, dp(height)));
    }

    void gap(LinearLayout target, int width) {
        target.addView(new View(context), new LinearLayout.LayoutParams(dp(width), 1));
    }

    void padding(View view, int x, int y) {
        view.setPadding(dp(x), dp(y), dp(x), dp(y));
    }

    void weight(LinearLayout row, View view) {
        row.addView(view, new LinearLayout.LayoutParams(0, -2, 1));
    }
}
