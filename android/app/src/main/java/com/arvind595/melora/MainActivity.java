package com.arvind595.melora;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ResolveInfo;
import android.graphics.Insets;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.RatingBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public final class MainActivity extends Activity {
    private enum Screen {
        HOME("Home"), SEARCH("Search"), LIBRARY("Library"), SETS("Sets"),
        SETTINGS("Settings"), MIX("Set"), DETAIL("Details");
        final String label;
        Screen(String label) { this.label = label; }
    }

    private static final int SAVE_FILE = 81, OPEN_BACKUP = 82;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService catalogExecutor = Executors.newSingleThreadExecutor();
    private final ExecutorService fileExecutor = Executors.newSingleThreadExecutor();
    private final Catalog catalog = new Catalog();
    private final Artwork artwork = new Artwork();
    private final List<Music> results = new ArrayList<>();
    private final Set<String> savedKeys = new LinkedHashSet<>();
    private final Runnable debouncedSearch = () -> runSearch(false);

    private LibraryStore store;
    private SharedPreferences preferences;
    private Design design;
    private LinearLayout window, nav, body, resultsArea;
    private ScrollView scroll;
    private EditText searchInput;
    private Screen current = Screen.HOME, detailOrigin = Screen.HOME;
    private Music detail;
    private LibraryStore.Mix activeMix;
    private Music.Kind kind = Music.Kind.SONG;
    private List<Music> collection = new ArrayList<>();
    private List<LibraryStore.Mix> mixes = new ArrayList<>();
    private Future<?> pendingSearch;
    private int revision, nextOffset;
    private boolean searching, moreResults;
    private String term = "", error = "", filter = "", tagFilter = "";
    private int sort;
    private int ratingFilter;
    private ToneGenerator tone;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        design = new Design(this);
        store = new LibraryStore(this);
        preferences = getSharedPreferences("native-settings", MODE_PRIVATE);
        if (saved != null) {
            term = saved.getString("searchTerm", "");
            try { kind = Music.Kind.valueOf(saved.getString("kind", "SONG")); }
            catch (IllegalArgumentException ignored) { kind = Music.Kind.SONG; }
        }
        makeWindow();
        refresh();
        Screen first = saved == null ? Screen.HOME : Screen.valueOf(saved.getString("screen", "HOME"));
        if (first == Screen.DETAIL || first == Screen.MIX) first = Screen.LIBRARY;
        show(first, false);
        if (first == Screen.SEARCH && !term.trim().isEmpty()) runSearch(false);
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        out.putString("screen", current.name());
        out.putString("searchTerm", term);
        out.putString("kind", kind.name());
        super.onSaveInstanceState(out);
    }

    private void makeWindow() {
        window = design.column();
        window.setBackgroundColor(Design.BG);
        if (Build.VERSION.SDK_INT >= 35) {
            getWindow().setDecorFitsSystemWindows(false);
            window.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                Insets keyboard = insets.getInsets(WindowInsets.Type.ime());
                view.setPadding(bars.left, bars.top, bars.right, Math.max(bars.bottom, keyboard.bottom));
                return WindowInsets.CONSUMED;
            });
        } else {
            getWindow().setStatusBarColor(Design.BG);
            getWindow().setNavigationBarColor(Design.BG);
        }
        setContentView(window);
    }

    private void refresh() {
        collection = store.music();
        mixes = store.mixes();
        savedKeys.clear();
        for (Music music : collection) savedKeys.add(music.key());
        if (activeMix != null) {
            for (LibraryStore.Mix mix : mixes) {
                if (mix.id().equals(activeMix.id())) { activeMix = mix; break; }
            }
        }
    }

    private void show(Screen screen, boolean animate) {
        if (current == Screen.SEARCH && screen != current) hideKeyboard();
        current = screen;
        searchInput = null;
        resultsArea = null;
        window.removeAllViews();

        LinearLayout header = design.row();
        design.padding(header, 18, 7);
        if (screen == Screen.SETTINGS || screen == Screen.MIX || screen == Screen.DETAIL) {
            header.addView(design.icon("‹", "Back", this::back));
            design.gap(header, 10);
        }
        TextView brand = design.text("Melora", 23, Design.TEXT, true);
        brand.setLetterSpacing(-.04f);
        design.weight(header, brand);
        if (screen != Screen.SETTINGS) header.addView(design.icon("⚙", "Settings", () -> show(Screen.SETTINGS, true)));
        window.addView(header, new LinearLayout.LayoutParams(-1, design.dp(62)));

        scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setClipToPadding(false);
        scroll.setFocusableInTouchMode(true);
        LinearLayout frame = design.column();
        frame.setGravity(Gravity.CENTER_HORIZONTAL);
        body = design.column();
        design.padding(body, 18, 10);
        int width = getResources().getDisplayMetrics().widthPixels;
        frame.addView(body, new LinearLayout.LayoutParams(Math.min(width, design.dp(760)), -2));
        scroll.addView(frame, new ScrollView.LayoutParams(-1, -2));
        window.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));

        switch (screen) {
            case HOME -> home();
            case SEARCH -> search();
            case LIBRARY -> library();
            case SETS -> sets();
            case MIX -> mix();
            case DETAIL -> detail();
            case SETTINGS -> settings();
        }
        design.space(body, 18);
        buildNav(screen);
        if (animate && motionEnabled()) {
            scroll.setAlpha(0f);
            scroll.setTranslationY(design.dp(6));
            scroll.animate().alpha(1f).translationY(0f).setDuration(175).start();
        }
    }

    private void buildNav(Screen screen) {
        nav = design.row();
        nav.setBackgroundColor(Design.PANEL);
        design.padding(nav, 8, 5);
        for (Screen destination : new Screen[]{Screen.HOME, Screen.SEARCH, Screen.LIBRARY, Screen.SETS}) {
            boolean selected = destination == screen || (destination == Screen.SETS && screen == Screen.MIX)
                    || (screen == Screen.DETAIL && detailOrigin == destination);
            LinearLayout tab = design.column();
            tab.setGravity(Gravity.CENTER);
            tab.setContentDescription(destination.label + (selected ? ", selected" : ""));
            tab.setSelected(selected);
            tab.setBackground(design.ripple(selected ? Design.RAISED : Design.PANEL, 18));
            NavIcon icon = new NavIcon(this, destination, selected ? Design.ACCENT : Design.MUTED);
            tab.addView(icon, new LinearLayout.LayoutParams(design.dp(24), design.dp(24)));
            design.space(tab, 3);
            tab.addView(design.text(destination.label, 11, selected ? Design.ACCENT : Design.MUTED, true));
            tab.setOnClickListener(view -> show(destination, true));
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, design.dp(54), 1);
            params.setMargins(design.dp(3), 0, design.dp(3), 0);
            nav.addView(tab, params);
        }
        window.addView(nav);
    }

    private void back() {
        if (current == Screen.DETAIL) show(detailOrigin, true);
        else if (current == Screen.MIX) show(Screen.SETS, true);
        else if (current != Screen.HOME) show(Screen.HOME, true);
        else super.onBackPressed();
    }

    @Override public void onBackPressed() { back(); }

    private void heading(String title, String description) {
        TextView label = design.text(title, 32, Design.TEXT, true);
        label.setLetterSpacing(-.045f);
        body.addView(label);
        if (!description.isEmpty()) {
            design.space(body, 6);
            body.addView(design.text(description, 14, Design.MUTED, false));
        }
        design.space(body, 18);
    }

    private void section(LinearLayout parent, String title, String action, Runnable run) {
        LinearLayout line = design.row();
        design.weight(line, design.text(title, 18, Design.TEXT, true));
        if (action != null) line.addView(design.action(action, false, run));
        parent.addView(line);
        design.space(parent, 9);
    }

    private void empty(LinearLayout parent, String title, String description, String action, Runnable run) {
        LinearLayout panel = design.column();
        panel.setBackground(design.shape(Design.PANEL, 19));
        design.padding(panel, 16, 17);
        panel.addView(design.text(title, 17, Design.TEXT, true));
        design.space(panel, 6);
        panel.addView(design.text(description, 14, Design.MUTED, false));
        if (action != null) {
            design.space(panel, 12);
            panel.addView(design.action(action, false, run), new LinearLayout.LayoutParams(-2, -2));
        }
        parent.addView(panel, new LinearLayout.LayoutParams(-1, -2));
    }

    private void home() {
        FrameLayout hero = new FrameLayout(this);
        hero.setBackground(design.shape(Design.PANEL, 26));
        hero.setClipToOutline(true);
        hero.addView(new Artwork.Sleeve(this, "home", true), new FrameLayout.LayoutParams(-1, -1));
        LinearLayout contents = design.column();
        design.padding(contents, 20, 21);
        TextView title = design.text("Find your\nnext favorite.", 35, Design.TEXT, true);
        title.setLetterSpacing(-.055f);
        contents.addView(title);
        design.space(contents, 12);
        TextView helper = design.text("Find a song by a few words.\nKeep it in your collection.", 14, 0xffeee5ff, false);
        contents.addView(helper);
        design.space(contents, 18);
        contents.addView(design.action("Search music  ↗", true, () -> openSearch("", true)),
                new LinearLayout.LayoutParams(-2, -2));
        hero.addView(contents, new FrameLayout.LayoutParams(-1, -2));
        body.addView(hero, new LinearLayout.LayoutParams(-1, -2));

        design.space(body, 17);
        LinearLayout stats = design.row();
        design.weight(stats, summary(String.valueOf(collection.size()), "Saved music", Screen.LIBRARY));
        design.gap(stats, 10);
        design.weight(stats, summary(String.valueOf(mixes.size()), "Your sets", Screen.SETS));
        body.addView(stats);

        design.space(body, 23);
        section(body, "Recently saved", collection.isEmpty() ? null : "View all", () -> show(Screen.LIBRARY, true));
        if (collection.isEmpty()) empty(body, "Your library is empty", "Save music from search or add a song yourself.",
                "Add a song", this::manual);
        for (int i = 0; i < Math.min(collection.size(), 5); i++) addMusicRow(body, collection.get(i), null);

        if (!mixes.isEmpty()) {
            design.space(body, 17);
            section(body, "Your sets", "View all", () -> show(Screen.SETS, true));
            for (int i = 0; i < Math.min(3, mixes.size()); i++) addMixRow(mixes.get(i));
        }
    }

    private View summary(String count, String label, Screen screen) {
        LinearLayout card = design.column();
        card.setBackground(design.ripple(Design.PANEL, 19));
        design.padding(card, 16, 12);
        card.addView(design.text(count, 25, Design.ACCENT, true));
        design.space(card, 4);
        card.addView(design.text(label, 13, Design.MUTED, true));
        card.setOnClickListener(view -> show(screen, true));
        return card;
    }

    private void openSearch(String query, boolean focus) {
        term = query;
        invalidateSearch();
        show(Screen.SEARCH, true);
        if (!query.trim().isEmpty()) runSearch(false);
        if (focus && searchInput != null) {
            searchInput.requestFocus();
            EditText field = searchInput;
            field.post(() -> {
                if (field == searchInput) getSystemService(InputMethodManager.class).showSoftInput(field, InputMethodManager.SHOW_IMPLICIT);
            });
        }
    }

    private void search() {
        heading("Search music", "");
        LinearLayout fieldRow = design.row();
        searchInput = edit("Song, artist, or album", term, false, false);
        searchInput.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        searchInput.setContentDescription("Catalog search");
        searchInput.setOnEditorActionListener((view, action, event) -> {
            if (action != EditorInfo.IME_ACTION_SEARCH) return false;
            submitSearch();
            return true;
        });
        design.weight(fieldRow, searchInput);
        design.gap(fieldRow, 8);
        fieldRow.addView(design.action("Search", true, this::submitSearch));
        body.addView(fieldRow);
        watch(searchInput, value -> {
            term = value;
            invalidateSearch();
            renderResults();
            if (!term.trim().isEmpty()) main.postDelayed(debouncedSearch, 425);
        });
        design.space(body, 12);
        LinearLayout tabs = design.row();
        for (Music.Kind option : Music.Kind.values()) {
            TextView tab = design.action(option.plural, option == kind, () -> {
                if (option == kind) return;
                kind = option;
                invalidateSearch();
                show(Screen.SEARCH, false);
                if (!term.trim().isEmpty()) runSearch(false);
            });
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, -2, 1);
            params.setMargins(0, 0, design.dp(5), 0);
            tabs.addView(tab, params);
        }
        body.addView(tabs);
        design.space(body, 16);
        resultsArea = design.column();
        body.addView(resultsArea);
        renderResults();
    }

    private void submitSearch() {
        main.removeCallbacks(debouncedSearch);
        hideKeyboard();
        runSearch(false);
    }

    private void invalidateSearch() {
        revision++;
        main.removeCallbacks(debouncedSearch);
        if (pendingSearch != null) pendingSearch.cancel(true);
        results.clear();
        nextOffset = 0;
        searching = false;
        moreResults = false;
        error = "";
    }

    private void runSearch(boolean append) {
        if (term.trim().isEmpty() || searching) return;
        if (!append) invalidateSearch();
        error = "";
        searching = true;
        int request = revision;
        String query = term.trim();
        Music.Kind category = kind;
        int offset = append ? nextOffset : 0;
        renderResults();
        pendingSearch = catalogExecutor.submit(() -> {
            try {
                Catalog.Page page = catalog.search(query, category, offset);
                main.post(() -> {
                    if (request != revision || isDestroyed()) return;
                    Set<String> keys = new LinkedHashSet<>();
                    for (Music item : results) keys.add(item.key());
                    for (Music item : page.items()) if (keys.add(item.key())) results.add(item);
                    nextOffset = page.nextOffset();
                    moreResults = page.hasMore();
                    searching = false;
                    renderResults();
                });
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            } catch (Exception failure) {
                main.post(() -> {
                    if (request != revision || isDestroyed()) return;
                    searching = false;
                    String message = failure.getMessage();
                    error = message != null && message.startsWith("MusicBrainz")
                            ? message : "Check your internet connection and try again.";
                    renderResults();
                });
            }
        });
    }

    private void renderResults() {
        if (resultsArea == null || current != Screen.SEARCH) return;
        resultsArea.removeAllViews();
        for (Music item : results) addMusicRow(resultsArea, item, null);
        if (searching) {
            LinearLayout loading = design.row();
            ProgressBar spinner = new ProgressBar(this);
            loading.addView(spinner, new LinearLayout.LayoutParams(design.dp(22), design.dp(22)));
            design.gap(loading, 10);
            loading.addView(design.text("Searching MusicBrainz…", 14, Design.MUTED, false));
            design.padding(loading, 8, 14);
            resultsArea.addView(loading);
        } else if (!error.isEmpty()) {
            empty(resultsArea, "Search couldn’t finish", error, "Retry", () -> runSearch(!results.isEmpty()));
            if (results.isEmpty()) resultsArea.addView(design.action("Add a song manually", false, this::manual));
        } else if (moreResults) {
            resultsArea.addView(design.action("More results", false, () -> runSearch(true)));
        } else if (results.isEmpty()) {
            if (term.trim().isEmpty()) empty(resultsArea, "Search by title or artist", "Try an artist's name, a song title, or Artist - Song.",
                    "Add a song manually", this::manual);
            else empty(resultsArea, "No results yet", "Try a different spelling or select another music type.",
                    "Add a song manually", this::manual);
        }
    }

    private static final class NavIcon extends View {
        private final Screen screen;
        private final android.graphics.Paint paint = new android.graphics.Paint(3);

        NavIcon(Context context, Screen screen, int color) {
            super(context);
            this.screen = screen;
            paint.setColor(color);
            paint.setStyle(android.graphics.Paint.Style.STROKE);
            paint.setStrokeWidth(1.65f);
            paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
            paint.setStrokeJoin(android.graphics.Paint.Join.ROUND);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }

        @Override protected void onDraw(android.graphics.Canvas canvas) {
            canvas.save();
            canvas.scale(getWidth() / 24f, getHeight() / 24f);
            android.graphics.Path path = new android.graphics.Path();
            switch (screen) {
                case HOME -> {
                    path.moveTo(3, 11); path.lineTo(12, 4); path.lineTo(21, 11);
                    path.lineTo(20, 11); path.lineTo(20, 20); path.lineTo(15, 20);
                    path.lineTo(15, 15); path.lineTo(9, 15); path.lineTo(9, 20);
                    path.lineTo(4, 20); path.lineTo(4, 11); path.close();
                }
                case SEARCH -> {
                    canvas.drawCircle(10.5f, 10.5f, 6.1f, paint);
                    path.moveTo(15, 15); path.lineTo(20, 20);
                }
                case LIBRARY -> {
                    path.moveTo(12, 20); path.cubicTo(8, 17, 3, 13.5f, 3, 9);
                    path.cubicTo(3, 4, 9.5f, 3.5f, 12, 8);
                    path.cubicTo(14.5f, 3.5f, 21, 4, 21, 9);
                    path.cubicTo(21, 13.5f, 16, 17, 12, 20);
                }
                case SETS -> {
                    path.moveTo(3, 8); path.lineTo(12, 4); path.lineTo(21, 8);
                    path.lineTo(12, 12); path.close();
                    path.moveTo(3, 12); path.lineTo(12, 16); path.lineTo(21, 12);
                    path.moveTo(3, 16); path.lineTo(12, 20); path.lineTo(21, 16);
                }
                default -> { }
            }
            canvas.drawPath(path, paint);
            canvas.restore();
        }
    }

    private void addMusicRow(LinearLayout target, Music item, LibraryStore.Mix membership) {
        LinearLayout panel = design.row();
        panel.setBackground(design.shape(Design.PANEL, 17));
        design.padding(panel, 8, 7);

        LinearLayout itemButton = design.row();
        itemButton.setBackground(design.ripple(Design.PANEL, 12));
        itemButton.setOnClickListener(view -> openDetails(item));
        itemButton.addView(artwork.tile(this, item), new LinearLayout.LayoutParams(design.dp(48), design.dp(48)));
        design.gap(itemButton, 10);
        LinearLayout labels = design.column();
        labels.addView(design.single(item.title, 15, Design.TEXT, true));
        String subtitle = item.subtitle().isEmpty() ? item.kind.label : item.subtitle();
        if (!item.durationLabel().isEmpty()) subtitle += "  ·  " + item.durationLabel();
        design.space(labels, 5);
        labels.addView(design.single(subtitle, 12, Design.MUTED, false));
        design.weight(itemButton, labels);
        design.weight(panel, itemButton);

        boolean saved = savedKeys.contains(item.key());
        TextView action = design.icon(membership != null ? "⋮" : saved ? "♥" : "♡",
                item.title + (membership != null ? ", set options" : saved ? ", saved options" : ", save"), () -> {
                    if (membership != null) showMixItemOptions(item, membership);
                    else if (savedKeys.contains(item.key())) openDetails(item);
                    else {
                        save(item);
                        showCurrent();
                    }
                });
        if (saved && membership == null) action.setTextColor(Design.PINK);
        panel.addView(action, new LinearLayout.LayoutParams(design.dp(48), design.dp(48)));
        target.addView(panel, new LinearLayout.LayoutParams(-1, -2));
        design.space(target, 6);
    }

    private void showCurrent() {
        if (current == Screen.SEARCH) renderResults();
        else {
            int position = scroll.getScrollY();
            show(current, false);
            scroll.post(() -> scroll.scrollTo(0, position));
        }
    }

    private void save(Music item) {
        if (savedKeys.contains(item.key())) return;
        store.save(item);
        refresh();
        feedback();
        toast("Saved to your library");
    }

    private void openDetails(Music item) {
        detailOrigin = current;
        detail = item;
        show(Screen.DETAIL, true);
    }

    private void detail() {
        if (detail == null) return;
        Music stored = store.find(detail.key());
        Music item = stored == null ? detail : stored;

        LinearLayout highlight = design.row();
        highlight.setBackground(design.shape(Design.PANEL, 22));
        design.padding(highlight, 12, 14);
        highlight.addView(artwork.tile(this, item), new LinearLayout.LayoutParams(design.dp(86), design.dp(86)));
        design.gap(highlight, 12);
        LinearLayout labels = design.column();
        labels.addView(design.text(item.title, 23, Design.TEXT, true));
        design.space(labels, 6);
        String subtitle = item.subtitle().isEmpty() ? item.kind.label : item.subtitle();
        labels.addView(design.text(subtitle, 13, Design.MUTED, false));
        design.weight(highlight, labels);
        body.addView(highlight);
        design.space(body, 12);

        LinearLayout buttons = design.row();
        design.weight(buttons, design.action("Open in " + player().label, true, () -> openPlayer(item, player(), null)));
        design.gap(buttons, 8);
        buttons.addView(design.icon("⋮", "Choose a music player", () -> playerPicker(item)));
        body.addView(buttons);
        design.space(body, 8);
        if (stored == null) {
            body.addView(design.action("Save to library", false, () -> { save(item); showCurrent(); }));
            return;
        }

        LinearLayout edit = design.row();
        design.weight(edit, design.action("Edit details", false, () -> editMetadata(item)));
        design.gap(edit, 8);
        design.weight(edit, design.action("Add to sets", false, () -> chooseSets(item)));
        body.addView(edit);
        design.space(body, 20);

        if (item.rating > 0) {
            section(body, "Rating", null, null);
            StringBuilder stars = new StringBuilder();
            for (int i = 0; i < 5; i++) stars.append(i < item.rating ? "★ " : "☆ ");
            TextView rating = design.text(stars.toString().trim(), 18, Design.ACCENT, false);
            rating.setContentDescription(item.rating + " out of 5 stars");
            body.addView(rating);
            design.space(body, 16);
        }
        if (!item.tags.isEmpty()) {
            section(body, "Tags", null, null);
            LinearLayout tags = horizontal(body);
            for (String tag : item.tags) {
                tags.addView(design.action(tag, false, () -> { tagFilter = tag; show(Screen.LIBRARY, true); }));
                design.gap(tags, 6);
            }
            design.space(body, 16);
        }
        if (!item.notes.isEmpty()) {
            section(body, "Notes", null, null);
            body.addView(design.text(item.notes, 15, Design.MUTED, false));
            design.space(body, 16);
        }
        if (!item.link.isEmpty()) {
            body.addView(design.action("Open saved link", false, () -> openPlayer(item, null, item.link)));
            design.space(body, 8);
        }
        if (!item.manual) {
            body.addView(design.action("View on MusicBrainz", false,
                    () -> openWebsite("https://musicbrainz.org/" + item.kind.endpoint + "/" + item.id)));
            design.space(body, 8);
        }
        body.addView(design.action("Remove from library", false, () -> new AlertDialog.Builder(this)
                .setTitle("Remove from library?")
                .setMessage("This also removes the item from your sets.")
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Remove", (dialog, choice) -> {
                    store.remove(item);
                    refresh();
                    showCurrent();
                }).show()));
    }

    private void library() {
        heading("Your library", collection.size() + (collection.size() == 1 ? " saved item" : " saved items"));
        LinearLayout toolbar = design.row();
        EditText field = edit("Filter your library", filter, false, false);
        field.setContentDescription("Filter your library");
        design.weight(toolbar, field);
        design.gap(toolbar, 8);
        toolbar.addView(design.icon("+", "Add a song manually", this::manual));
        body.addView(toolbar);
        design.space(body, 10);
        LinearLayout controls = horizontal(body);
        controls.addView(design.action(tagFilter.isEmpty() ? "Tags" : "Tag · " + tagFilter, !tagFilter.isEmpty(), this::tagPicker));
        design.gap(controls, 7);
        controls.addView(design.action(ratingFilter == 0 ? "Rating" : ratingFilter + "+ stars", ratingFilter != 0, this::ratingPicker));
        design.gap(controls, 7);
        controls.addView(design.action(new String[]{"Recently added", "A to Z", "Highest rated"}[sort], false, this::sortPicker));
        design.space(body, 14);
        LinearLayout list = design.column();
        body.addView(list);
        renderLibrary(list);
        watch(field, value -> {
            filter = value;
            renderLibrary(list);
        });
    }

    private void renderLibrary(LinearLayout target) {
        target.removeAllViews();
        List<Music> visible = new ArrayList<>();
        String query = filter.trim().toLowerCase(Locale.ROOT);
        for (Music item : collection) {
            String text = (item.query() + " " + item.album + " " + String.join(" ", item.tags)).toLowerCase(Locale.ROOT);
            if (text.contains(query) && (tagFilter.isEmpty() || item.tags.contains(tagFilter))
                    && item.rating >= ratingFilter) visible.add(item);
        }
        if (sort == 1) visible.sort(Comparator.comparing(item -> item.title, String.CASE_INSENSITIVE_ORDER));
        if (sort == 2) visible.sort(Comparator.comparingInt((Music item) -> item.rating).reversed());
        addLibraryPage(target, visible, 0);
        if (visible.isEmpty()) {
            if (collection.isEmpty()) empty(target, "Nothing saved yet", "Browse the catalog or add a song manually.",
                    "Search music", () -> openSearch("", true));
            else empty(target, "No matching items", "Try clearing your tag and rating filters.",
                    "Clear filters", () -> { filter = ""; tagFilter = ""; ratingFilter = 0; showCurrent(); });
        }
    }

    private void addLibraryPage(LinearLayout target, List<Music> entries, int start) {
        int end = Math.min(start + 35, entries.size());
        for (int i = start; i < end; i++) addMusicRow(target, entries.get(i), null);
        if (end < entries.size()) {
            TextView more = design.action("Show more saved music", false, () -> {
                target.removeViewAt(target.getChildCount() - 1);
                addLibraryPage(target, entries, end);
            });
            target.addView(more);
        }
    }

    private void tagPicker() {
        Set<String> tags = new java.util.TreeSet<>();
        for (Music item : collection) tags.addAll(item.tags);
        List<String> choices = new ArrayList<>();
        choices.add("All tags");
        choices.addAll(tags);
        new AlertDialog.Builder(this).setTitle("Filter by tag")
                .setSingleChoiceItems(choices.toArray(new String[0]), Math.max(0, choices.indexOf(tagFilter)), (dialog, index) -> {
                    tagFilter = index == 0 ? "" : choices.get(index);
                    dialog.dismiss();
                    showCurrent();
                }).setNegativeButton("Cancel", null).show();
    }

    private void ratingPicker() {
        new AlertDialog.Builder(this).setTitle("Minimum rating")
                .setSingleChoiceItems(new String[]{"Any rating", "1 star", "2 stars", "3 stars", "4 stars", "5 stars"},
                        ratingFilter, (dialog, index) -> {
                            ratingFilter = index;
                            dialog.dismiss();
                            showCurrent();
                        }).setNegativeButton("Cancel", null).show();
    }

    private void sortPicker() {
        new AlertDialog.Builder(this).setTitle("Sort library")
                .setSingleChoiceItems(new String[]{"Recently added", "A to Z", "Highest rated"}, sort, (dialog, index) -> {
                    sort = index;
                    dialog.dismiss();
                    showCurrent();
                }).setNegativeButton("Cancel", null).show();
    }

    private void manual() {
        LinearLayout form = form();
        EditText title = field(form, "Song title", "", false, false);
        EditText artist = field(form, "Artist", "", false, false);
        EditText album = field(form, "Album (optional)", "", false, false);
        EditText link = field(form, "Player link (optional)", "", false, true);
        saveDialog("Add a song manually", form, () -> {
            String name = text(title);
            if (name.isEmpty()) { title.setError("Enter a song title"); return false; }
            String address = text(link);
            if (!address.isEmpty() && !Transfer.isWebLink(address)) { link.setError("Enter an HTTP or HTTPS link"); return false; }
            Music item = Music.manual(name, text(artist), text(album));
            item.link = address;
            save(item);
            openDetails(item);
            return true;
        });
    }

    private void editMetadata(Music item) {
        LinearLayout form = form();
        EditText tags = field(form, "Tags separated by commas", String.join(", ", item.tags), false, false);
        EditText notes = field(form, "Notes", item.notes, true, false);
        EditText link = field(form, "Player link (optional)", item.link, false, true);
        form.addView(design.text("Your rating", 13, Design.MUTED, true));
        RatingBar stars = new RatingBar(this);
        stars.setNumStars(5);
        stars.setStepSize(1);
        stars.setRating(item.rating);
        stars.setContentDescription("Your rating");
        form.addView(stars, new LinearLayout.LayoutParams(-2, -2));
        saveDialog("Edit saved music", form, () -> {
            String address = text(link);
            if (!address.isEmpty() && !Transfer.isWebLink(address)) { link.setError("Enter an HTTP or HTTPS link"); return false; }
            item.tags.clear();
            item.tags.addAll(LibraryStore.parseTags(text(tags)));
            item.notes = text(notes);
            item.link = address;
            item.rating = (int) stars.getRating();
            store.save(item);
            refresh();
            feedback();
            showCurrent();
            return true;
        });
    }

    private void sets() {
        heading("Your sets", "Group music by mood, activity, or anything you choose.");
        LinearLayout actions = design.row();
        design.weight(actions, design.action("+ New set", true, () -> editMix(null, null)));
        design.gap(actions, 8);
        design.weight(actions, design.action("Mood presets", false, this::presets));
        body.addView(actions);
        design.space(body, 14);
        if (mixes.isEmpty()) empty(body, "No sets yet", "Try a set for late-night listening, road trips, or workouts.", null, null);
        for (LibraryStore.Mix item : mixes) addMixRow(item);
    }

    private void addMixRow(LibraryStore.Mix mix) {
        LinearLayout row = design.row();
        design.padding(row, 12, 9);
        row.setBackground(design.ripple(Design.PANEL, 18));
        TextView artwork = design.text("≋", 24, 0xff201a2c, true);
        artwork.setGravity(Gravity.CENTER);
        artwork.setBackground(design.shape(mix.color(), 12));
        row.addView(artwork, new LinearLayout.LayoutParams(design.dp(46), design.dp(46)));
        design.gap(row, 12);
        LinearLayout labels = design.column();
        labels.addView(design.single(mix.name(), 16, Design.TEXT, true));
        design.space(labels, 5);
        labels.addView(design.single((mix.category().isEmpty() ? "" : mix.category() + "  ·  ")
                + mix.count() + (mix.count() == 1 ? " item" : " items"), 12, Design.MUTED, false));
        design.weight(row, labels);
        row.addView(design.text("›", 23, Design.MUTED, true));
        row.setOnClickListener(view -> { activeMix = mix; show(Screen.MIX, true); });
        body.addView(row);
        design.space(body, 7);
    }

    private void presets() {
        String[] names = {"Chill", "Focus", "Workout", "Road trip", "Late night"};
        boolean[] selected = {true, true, true, true, true};
        new AlertDialog.Builder(this).setTitle("Add mood sets")
                .setMultiChoiceItems(names, selected, (dialog, index, checked) -> selected[index] = checked)
                .setNegativeButton("Cancel", null).setPositiveButton("Add", (dialog, choice) -> {
                    Set<String> existing = new LinkedHashSet<>();
                    for (LibraryStore.Mix mix : mixes) existing.add(mix.name().toLowerCase(Locale.ROOT));
                    for (int i = 0; i < names.length; i++) {
                        if (selected[i] && !existing.contains(names[i].toLowerCase(Locale.ROOT))) {
                            store.saveMix(null, names[i], "Mood", "", Design.COLORS[i]);
                        }
                    }
                    refresh();
                    showCurrent();
                }).show();
    }

    private void editMix(LibraryStore.Mix existing, Music addItem) {
        LinearLayout form = form();
        EditText title = field(form, "Set name", existing == null ? "" : existing.name(), false, false);
        EditText category = field(form, "Category (optional)", existing == null ? "" : existing.category(), false, false);
        EditText description = field(form, "Description (optional)", existing == null ? "" : existing.description(), true, false);
        int[] selected = {existing == null ? Design.COLORS[mixes.size() % Design.COLORS.length] : existing.color()};
        LinearLayout colors = design.row();
        List<TextView> swatches = new ArrayList<>();
        for (int i = 0; i < Design.COLORS.length; i++) {
            int color = Design.COLORS[i];
            TextView button = design.text(color == selected[0] ? "✓" : "", 17, 0xff201a2c, true);
            button.setBackground(design.ripple(color, 16));
            button.setGravity(Gravity.CENTER);
            button.setContentDescription(new String[]{"Lavender", "Rose", "Mint", "Amber", "Blue"}[i]);
            button.setOnClickListener(view -> {
                selected[0] = color;
                for (TextView swatch : swatches) swatch.setText(swatch == button ? "✓" : "");
            });
            swatches.add(button);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, design.dp(48), 1);
            params.setMargins(0, 0, design.dp(5), 0);
            colors.addView(button, params);
        }
        form.addView(colors);
        saveDialog(existing == null ? "New set" : "Edit set", form, () -> {
            String name = text(title);
            if (name.isEmpty()) { title.setError("Enter a set name"); return false; }
            LibraryStore.Mix edited = store.saveMix(existing == null ? null : existing.id(), name,
                    text(category), text(description), selected[0]);
            if (addItem != null) {
                if (!savedKeys.contains(addItem.key())) store.save(addItem);
                store.include(edited.id(), addItem.key());
            }
            if (existing != null && current == Screen.MIX) activeMix = edited;
            refresh();
            feedback();
            showCurrent();
            return true;
        });
    }

    private void mix() {
        if (activeMix == null) return;
        LibraryStore.Mix group = activeMix;
        List<Music> entries = store.music(group.id());
        heading(group.name(), group.description().isEmpty()
                ? entries.size() + (entries.size() == 1 ? " item" : " items")
                : group.description());
        LinearLayout actions = design.row();
        design.weight(actions, design.action("Add music", true, () -> addToMix(group)));
        design.gap(actions, 7);
        design.weight(actions, design.action("Export", false, () -> exportPicker(group)));
        design.gap(actions, 7);
        actions.addView(design.icon("⋮", "Set options", () -> mixOptions(group)));
        body.addView(actions);
        design.space(body, 14);
        if (entries.isEmpty()) empty(body, "This set is empty", "Add songs, albums, or artists from your library.", null, null);
        for (Music item : entries) addMusicRow(body, item, group);
    }

    private void addToMix(LibraryStore.Mix group) {
        if (collection.isEmpty()) {
            toast("Save some music first");
            return;
        }
        Set<String> already = new LinkedHashSet<>();
        for (Music item : store.music(group.id())) already.add(item.key());
        List<Music> available = new ArrayList<>();
        for (Music item : collection) if (!already.contains(item.key())) available.add(item);
        if (available.isEmpty()) { toast("All saved music is already in this set"); return; }
        String[] titles = new String[available.size()];
        boolean[] selected = new boolean[available.size()];
        for (int i = 0; i < titles.length; i++) titles[i] = available.get(i).title + "  ·  " + available.get(i).kind.label;
        new AlertDialog.Builder(this).setTitle("Add saved music")
                .setMultiChoiceItems(titles, selected, (dialog, index, checked) -> selected[index] = checked)
                .setNegativeButton("Cancel", null).setPositiveButton("Add", (dialog, choice) -> {
                    for (int i = 0; i < selected.length; i++) if (selected[i]) store.include(group.id(), available.get(i).key());
                    refresh();
                    showCurrent();
                }).show();
    }

    private void chooseSets(Music item) {
        if (mixes.isEmpty()) { editMix(null, item); return; }
        List<LibraryStore.Mix> available = new ArrayList<>(mixes);
        Set<String> selection = store.memberships(item.key());
        String[] names = new String[available.size()];
        boolean[] checked = new boolean[available.size()];
        for (int i = 0; i < available.size(); i++) {
            names[i] = available.get(i).name();
            checked[i] = selection.contains(available.get(i).id());
        }
        new AlertDialog.Builder(this).setTitle("Add to sets")
                .setMultiChoiceItems(names, checked, (dialog, index, marked) -> {
                    String id = available.get(index).id();
                    if (marked) selection.add(id);
                    else selection.remove(id);
                }).setNeutralButton("New set", (dialog, ignored) -> editMix(null, item))
                .setNegativeButton("Cancel", null).setPositiveButton("Save", (dialog, ignored) -> {
                    store.assign(item, selection);
                    refresh();
                    feedback();
                    showCurrent();
                }).show();
    }

    private void showMixItemOptions(Music item, LibraryStore.Mix group) {
        new AlertDialog.Builder(this).setTitle(item.title)
                .setItems(new String[]{"Open in " + player().label, "Remove from this set"}, (dialog, index) -> {
                    if (index == 0) openPlayer(item, player(), null);
                    else { store.removeFromMix(group.id(), item); refresh(); showCurrent(); }
                }).show();
    }

    private void mixOptions(LibraryStore.Mix group) {
        new AlertDialog.Builder(this).setTitle(group.name())
                .setItems(new String[]{"Edit set", "Delete set"}, (dialog, index) -> {
                    if (index == 0) editMix(group, null);
                    else new AlertDialog.Builder(this).setTitle("Delete this set?")
                            .setMessage("Its music will still be in your library.")
                            .setNegativeButton("Cancel", null).setPositiveButton("Delete", (confirm, ignored) -> {
                                store.removeMix(group.id());
                                activeMix = null;
                                refresh();
                                show(Screen.SETS, true);
                            }).show();
                }).show();
    }

    private void settings() {
        heading("Settings", "");
        body.addView(design.action("Default player · " + player().label, false, () -> {
            String[] names = Arrays.stream(Player.values()).map(option -> option.label).toArray(String[]::new);
            new AlertDialog.Builder(this).setTitle("Default player")
                    .setSingleChoiceItems(names, player().ordinal(), (dialog, index) -> {
                        preferences.edit().putString("player", Player.values()[index].name()).apply();
                        dialog.dismiss();
                        showCurrent();
                    }).setNegativeButton("Cancel", null).show();
        }));
        design.space(body, 8);
        addSwitch("Prefer installed music apps", "prefer_apps", true);
        addSwitch("Sound feedback", "sound", true);
        addSwitch("Screen transitions", "motion", true);

        design.space(body, 18);
        section(body, "Your data", null, null);
        body.addView(design.action("Export library", false, () -> exportPicker(null)));
        design.space(body, 8);
        body.addView(design.action("Import a backup", false, this::selectBackup));
        design.space(body, 12);
        body.addView(design.text("Melora stores your library on this device. Catalog searches and player links use the internet.",
                13, Design.MUTED, false));
        design.space(body, 18);
        body.addView(design.action("MusicBrainz catalog", false, () -> openWebsite("https://musicbrainz.org/")));
    }

    private void addSwitch(String title, String key, boolean defaultValue) {
        android.widget.Switch setting = new android.widget.Switch(this);
        setting.setText(title);
        setting.setTextColor(Design.TEXT);
        setting.setTextSize(15);
        setting.setMinHeight(design.dp(52));
        design.padding(setting, 13, 4);
        setting.setBackground(design.shape(Design.PANEL, 14));
        setting.setChecked(preferences.getBoolean(key, defaultValue));
        setting.setOnCheckedChangeListener((view, checked) -> preferences.edit().putBoolean(key, checked).apply());
        body.addView(setting);
        design.space(body, 7);
    }

    private Player player() {
        try { return Player.valueOf(preferences.getString("player", "SPOTIFY")); }
        catch (IllegalArgumentException ignored) { return Player.SPOTIFY; }
    }

    private void playerPicker(Music item) {
        String[] names = Arrays.stream(Player.values()).map(option -> option.label).toArray(String[]::new);
        new AlertDialog.Builder(this).setTitle("Open in a player")
                .setItems(names, (dialog, index) -> openPlayer(item, Player.values()[index], null)).show();
    }

    private void openPlayer(Music item, Player selected, String customLink) {
        String address = customLink == null ? selected.url(item) : customLink;
        if (!Transfer.isWebLink(address)) return;
        if (preferences.getBoolean("prefer_apps", true)) {
            Intent intent = webIntent(address);
            if (selected != null) {
                intent.setPackage(selected.app);
                if (launch(intent)) return;
            }
            if (launch(webIntent(address))) return;
        } else if (openWebsite(address)) return;
        toast("No app could open this link");
    }

    private Intent webIntent(String address) {
        return new Intent(Intent.ACTION_VIEW, Uri.parse(address)).addCategory(Intent.CATEGORY_BROWSABLE);
    }

    private boolean openWebsite(String address) {
        Intent browserCheck = webIntent("https://example.com/");
        ResolveInfo knownDefault = getPackageManager().resolveActivity(browserCheck, android.content.pm.PackageManager.MATCH_DEFAULT_ONLY);
        if (knownDefault != null && !"android".equals(knownDefault.activityInfo.packageName)) {
            if (launch(webIntent(address).setPackage(knownDefault.activityInfo.packageName))) return true;
        }
        List<Intent> browsers = new ArrayList<>();
        for (ResolveInfo browser : getPackageManager().queryIntentActivities(browserCheck,
                android.content.pm.PackageManager.MATCH_DEFAULT_ONLY)) {
            browsers.add(webIntent(address).setPackage(browser.activityInfo.packageName));
        }
        if (browsers.isEmpty()) return launch(webIntent(address));
        if (browsers.size() == 1) return launch(browsers.get(0));
        Intent chooser = Intent.createChooser(browsers.remove(0), "Open in a browser");
        chooser.putExtra(Intent.EXTRA_INITIAL_INTENTS, browsers.toArray(new Intent[0]));
        return launch(chooser);
    }

    private boolean launch(Intent intent) {
        try { startActivity(intent); return true; }
        catch (ActivityNotFoundException | SecurityException ignored) { return false; }
    }

    private void exportPicker(LibraryStore.Mix mix) {
        Transfer.Type[] types = Transfer.Type.values();
        String[] labels = Arrays.stream(types).map(format -> format.label).toArray(String[]::new);
        new AlertDialog.Builder(this).setTitle(mix == null ? "Export library" : "Export " + mix.name())
                .setItems(labels, (dialog, index) -> prepareExport(types[index], mix)).show();
    }

    private void prepareExport(Transfer.Type type, LibraryStore.Mix mix) {
        try {
            Player selected = player();
            Transfer.Export export = Transfer.create(type, store, mix, selected);
            try (OutputStream stream = openFileOutput("pending-export", MODE_PRIVATE)) {
                stream.write(export.text().getBytes(StandardCharsets.UTF_8));
            }
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(export.mime()).putExtra(Intent.EXTRA_TITLE, export.filename());
            startActivityForResult(intent, SAVE_FILE);
        } catch (Exception error) {
            deleteFile("pending-export");
            toast("Couldn’t prepare the export");
        }
    }

    private void selectBackup() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
        try { startActivityForResult(intent, OPEN_BACKUP); }
        catch (ActivityNotFoundException error) { toast("Android’s file picker is unavailable"); }
    }

    @Override protected void onActivityResult(int code, int result, Intent response) {
        super.onActivityResult(code, result, response);
        if (result != RESULT_OK || response == null || response.getData() == null) {
            if (code == SAVE_FILE) deleteFile("pending-export");
            return;
        }
        Uri uri = response.getData();
        if (code == SAVE_FILE) fileExecutor.submit(() -> saveDocument(uri));
        if (code == OPEN_BACKUP) fileExecutor.submit(() -> importDocument(uri));
    }

    private void saveDocument(Uri uri) {
        try (InputStream data = openFileInput("pending-export");
                OutputStream destination = getContentResolver().openOutputStream(uri, "wt")) {
            if (destination == null) throw new java.io.IOException("The destination could not be opened.");
            byte[] buffer = new byte[8192];
            int read;
            while ((read = data.read(buffer)) != -1) destination.write(buffer, 0, read);
            main.post(() -> toast("Export saved"));
        } catch (Exception failure) {
            main.post(() -> toast("Couldn’t save the export"));
        } finally {
            deleteFile("pending-export");
        }
    }

    private void importDocument(Uri uri) {
        try (InputStream stream = getContentResolver().openInputStream(uri)) {
            String text = Transfer.readText(stream, 10_000_000);
            if (!isDestroyed()) {
                int count = Transfer.restore(store, text);
                main.post(() -> {
                    if (isDestroyed()) return;
                    refresh();
                    showCurrent();
                    toast(count + (count == 1 ? " backup item processed" : " backup items processed"));
                });
            }
        } catch (Exception failure) {
            android.util.Log.w("Melora", "Backup import failed", failure);
            main.post(() -> toast("Couldn’t import this Melora backup"));
        }
    }

    private LinearLayout horizontal(LinearLayout target) {
        HorizontalScrollView scroller = new HorizontalScrollView(this);
        scroller.setHorizontalScrollBarEnabled(false);
        LinearLayout row = design.row();
        scroller.addView(row);
        target.addView(scroller, new LinearLayout.LayoutParams(-1, -2));
        return row;
    }

    private LinearLayout form() {
        LinearLayout form = design.column();
        design.padding(form, 20, 10);
        return form;
    }

    private EditText field(LinearLayout form, String label, String value, boolean multiline, boolean uri) {
        form.addView(design.text(label, 12, Design.MUTED, true));
        design.space(form, 5);
        EditText field = edit(label, value, multiline, uri);
        form.addView(field, new LinearLayout.LayoutParams(-1, -2));
        design.space(form, 12);
        return field;
    }

    private EditText edit(String hint, String value, boolean multiline, boolean uri) {
        EditText field = new EditText(this);
        field.setTextSize(15);
        field.setHint(hint);
        field.setHintTextColor(Design.MUTED);
        field.setTextColor(Design.TEXT);
        field.setInputType(InputType.TYPE_CLASS_TEXT | (uri ? InputType.TYPE_TEXT_VARIATION_URI
                : multiline ? InputType.TYPE_TEXT_FLAG_MULTI_LINE : InputType.TYPE_TEXT_FLAG_CAP_SENTENCES));
        if (!multiline) field.setSingleLine();
        else field.setMinLines(2);
        int max = uri ? 2048 : multiline ? 5000 : 240;
        field.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(max)});
        field.setBackground(design.shape(Design.RAISED, 14));
        design.padding(field, 13, 11);
        field.setMinHeight(design.dp(48));
        field.setText(value);
        return field;
    }

    private void saveDialog(String title, LinearLayout content, java.util.function.BooleanSupplier submit) {
        ScrollView scroller = new ScrollView(this);
        scroller.addView(content);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle(title).setView(scroller)
                .setNegativeButton("Cancel", null).setPositiveButton("Save", null).create();
        dialog.setOnShowListener(view -> dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(button -> {
            if (submit.getAsBoolean()) dialog.dismiss();
        }));
        dialog.show();
    }

    private void watch(EditText field, java.util.function.Consumer<String> changed) {
        field.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) { changed.accept(s.toString()); }
            @Override public void afterTextChanged(Editable s) {}
        });
    }

    private static String text(EditText field) { return field.getText().toString().trim(); }

    private void hideKeyboard() {
        View focus = getCurrentFocus();
        if (focus != null) {
            getSystemService(InputMethodManager.class).hideSoftInputFromWindow(focus.getWindowToken(), 0);
            focus.clearFocus();
        }
    }

    private boolean motionEnabled() {
        return preferences.getBoolean("motion", true)
                && android.animation.ValueAnimator.areAnimatorsEnabled();
    }

    private void feedback() {
        window.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
        if (!preferences.getBoolean("sound", true)) return;
        try {
            if (tone == null) tone = new ToneGenerator(AudioManager.STREAM_MUSIC, 22);
            tone.startTone(ToneGenerator.TONE_PROP_BEEP, 85);
        } catch (RuntimeException ignored) {
            // Some devices disallow a tone generator when their audio output is unavailable.
        }
    }

    private void toast(String message) {
        if (!isDestroyed()) Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
    }

    @Override public void onConfigurationChanged(android.content.res.Configuration configuration) {
        super.onConfigurationChanged(configuration);
        show(current, false);
    }

    @Override protected void onDestroy() {
        invalidateSearch();
        artwork.close();
        catalogExecutor.shutdownNow();
        fileExecutor.submit(store::close);
        fileExecutor.shutdown();
        if (tone != null) tone.release();
        main.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}
