package com.arvind595.melora;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.SweepGradient;
import android.view.View;
import android.util.LruCache;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class Artwork implements AutoCloseable {
    private final ExecutorService images = Executors.newFixedThreadPool(3);
    private final LruCache<String, Bitmap> cached = new LruCache<String, Bitmap>(7 * 1024 * 1024) {
        @Override protected int sizeOf(String id, Bitmap value) { return value.getByteCount(); }
    };
    private final LruCache<String, Boolean> unavailable = new LruCache<>(80);

    View tile(Context context, Music item) {
        Sleeve view = new Sleeve(context, item == null ? "" : item.key(), false);
        if (item == null || !item.coverGroup.matches("(?i)[0-9a-f-]{36}")) return view;
        String id = item.coverGroup;
        Bitmap existing = cached.get(id);
        if (existing != null) view.setBitmap(existing);
        else if (unavailable.get(id) == null) images.execute(() -> {
            Bitmap image = cached.get(id);
            if (image == null) image = fetch(id);
            if (image != null) {
                cached.put(id, image);
                Bitmap result = image;
                view.post(() -> view.setBitmap(result));
            }
        });
        return view;
    }

    private Bitmap fetch(String id) {
        HttpURLConnection connection = null;
        try {
            connection = (HttpURLConnection) new URL("https://coverartarchive.org/release-group/" + id + "/front-250").openConnection();
            connection.setConnectTimeout(4000);
            connection.setReadTimeout(4000);
            connection.setRequestProperty("User-Agent", Catalog.USER_AGENT);
            int status = connection.getResponseCode();
            if (status == 404) unavailable.put(id, true);
            if (status != 200 || connection.getContentLengthLong() > 2_000_000) return null;
            try (InputStream stream = connection.getInputStream()) {
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inPreferredConfig = Bitmap.Config.RGB_565;
                return BitmapFactory.decodeStream(stream, null, options);
            }
        } catch (Exception ignored) {
            return null;
        } finally {
            if (connection != null) connection.disconnect();
        }
    }

    @Override public void close() { images.shutdownNow(); }

    static final class Sleeve extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private final Path clip = new Path();
        private final int tint;
        private final boolean hero;
        private Bitmap bitmap;

        Sleeve(Context context, String seed, boolean hero) {
            super(context);
            this.hero = hero;
            tint = Design.COLORS[Math.floorMod(seed.hashCode(), Design.COLORS.length)];
        }

        void setBitmap(Bitmap bitmap) {
            this.bitmap = bitmap;
            invalidate();
        }

        @Override protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            float width = getWidth(), height = getHeight();
            if (width == 0 || height == 0) return;
            int checkpoint = canvas.save();
            if (!hero) {
                clip.reset();
                clip.addRoundRect(0, 0, width, height, width / 6, width / 6, Path.Direction.CW);
                canvas.clipPath(clip);
                if (bitmap != null) {
                    int size = Math.min(bitmap.getWidth(), bitmap.getHeight());
                    int x = (bitmap.getWidth() - size) / 2, y = (bitmap.getHeight() - size) / 2;
                    canvas.drawBitmap(bitmap, new Rect(x, y, x + size, y + size), new RectF(0, 0, width, height), paint);
                    canvas.restoreToCount(checkpoint);
                    return;
                }
            }
            paint.setShader(new LinearGradient(0, 0, width, height,
                    hero ? 0xff211a39 : tint, hero ? 0xff504479 : 0xff29203d, Shader.TileMode.CLAMP));
            canvas.drawRect(0, 0, width, height, paint);
            paint.setShader(null);
            float radius = Math.min(width, height) * (hero ? .54f : .34f);
            disc(canvas, width * (hero ? .92f : .53f), height * (hero ? .39f : .50f), radius);
            if (hero) {
                paint.setShader(new LinearGradient(0, 0, width * .93f, 0,
                        new int[]{0xff211a39, 0xff211a39, 0x00211a39},
                        new float[]{0f, .42f, 1f}, Shader.TileMode.CLAMP));
                canvas.drawRect(0, 0, width, height, paint);
                paint.setShader(null);
            }
            canvas.restoreToCount(checkpoint);
        }

        private void disc(Canvas canvas, float x, float y, float radius) {
            paint.setShader(new SweepGradient(x, y, new int[]{0xff161320, 0xff554470,
                    0xff1e182e, 0xff30263f, 0xff685782, 0xff161320}, null));
            canvas.drawCircle(x, y, radius, paint);
            paint.setShader(null);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1, radius / 150));
            paint.setColor(0x38ddcaff);
            int grooves = hero ? 25 : 7;
            for (int i = 1; i <= grooves; i++) canvas.drawCircle(x, y,
                    radius * (.35f + .65f * i / grooves), paint);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(hero ? 0xffbc9cff : tint);
            canvas.drawCircle(x, y, radius * .30f, paint);
            paint.setColor(0xff281d40);
            canvas.drawCircle(x, y, radius * .039f, paint);
        }
    }
}
