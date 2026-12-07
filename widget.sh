#!/bin/bash
# Cria o widget nativo, o atalho do ícone e o botão "Feito" dentro do projeto gerado pelo Capacitor
set -e
J=android/app/src/main/java/com/tarefas/casa
R=android/app/src/main/res
mkdir -p $J $R/layout $R/xml $R/drawable $R/values

cat > $J/MainActivity.java <<'EOF'
package com.tarefas.casa;

import android.Manifest;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
  @Override
  public void onCreate(Bundle savedInstanceState) {
    registerPlugin(WidgetBridgePlugin.class);
    super.onCreate(savedInstanceState);
    handle(getIntent());
    if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(Manifest.permission.READ_CALENDAR) != PackageManager.PERMISSION_GRANTED) {
      requestPermissions(new String[]{Manifest.permission.READ_CALENDAR}, 77);
    }
  }

  @Override
  public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults);
    if (requestCode == 77) WidgetBridgePlugin.refresh(this);
  }

  @Override
  public void onResume() {
    super.onResume();
    WidgetBridgePlugin.refresh(this);
  }

  @Override
  protected void onNewIntent(Intent intent) {
    super.onNewIntent(intent);
    handle(intent);
  }

  private void handle(Intent i) {
    if (i == null) return;
    if (i.hasExtra("task_id")) {
      WidgetBridgePlugin.setPending(this, i.getStringExtra("task_id"));
      i.removeExtra("task_id");
    } else if (i.hasExtra("quick")) {
      WidgetBridgePlugin.setPending(this, "__quick");
      i.removeExtra("quick");
    }
  }
}
EOF

cat > $J/WidgetBridgePlugin.java <<'EOF'
package com.tarefas.casa;

import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import org.json.JSONArray;
import org.json.JSONObject;

@CapacitorPlugin(name = "WidgetBridge")
public class WidgetBridgePlugin extends Plugin {
  static final String PREFS = "tarefas_widget";

  static void setPending(Context c, String id) {
    c.getSharedPreferences(PREFS, 0).edit().putString("pending", id).apply();
  }

  static void markDone(Context c, String id) {
    SharedPreferences sp = c.getSharedPreferences(PREFS, 0);
    try {
      JSONObject o = new JSONObject(sp.getString("data", "{}"));
      JSONArray a = o.optJSONArray("items");
      JSONArray n = new JSONArray();
      if (a != null) {
        for (int k = 0; k < a.length(); k++) {
          JSONObject it = a.getJSONObject(k);
          if (!id.equals(it.optString("id"))) n.put(it);
        }
      }
      o.put("items", n);
      JSONArray tk = o.optJSONArray("tasks");
      JSONArray n2 = new JSONArray();
      if (tk != null) {
        for (int k = 0; k < tk.length(); k++) {
          JSONObject it = tk.getJSONObject(k);
          if (!id.equals(it.optString("id"))) n2.put(it);
        }
      }
      o.put("tasks", n2);
      JSONArray d = new JSONArray(sp.getString("dones", "[]"));
      d.put(id);
      sp.edit().putString("data", o.toString()).putString("dones", d.toString()).apply();
    } catch (Exception e) {}
    refresh(c);
  }

  @PluginMethod
  public void update(PluginCall call) {
    String json = call.getString("json", "{}");
    Context c = getContext();
    c.getSharedPreferences(PREFS, 0).edit().putString("data", json).apply();
    refresh(c);
    call.resolve();
  }

  @PluginMethod
  public void getPending(PluginCall call) {
    SharedPreferences sp = getContext().getSharedPreferences(PREFS, 0);
    String id = sp.getString("pending", "");
    sp.edit().remove("pending").apply();
    JSObject o = new JSObject();
    o.put("id", id);
    call.resolve(o);
  }

  @PluginMethod
  public void getDone(PluginCall call) {
    SharedPreferences sp = getContext().getSharedPreferences(PREFS, 0);
    String s = sp.getString("dones", "[]");
    sp.edit().remove("dones").apply();
    JSObject o = new JSObject();
    try {
      o.put("ids", new JSArray(s));
    } catch (Exception e) {
      o.put("ids", new JSArray());
    }
    call.resolve(o);
  }

  static void refresh(Context c) {
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    int[] ids = m.getAppWidgetIds(new ComponentName(c, TarefasWidget.class));
    if (ids.length == 0) return;
    Intent i = new Intent(c, TarefasWidget.class);
    i.setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE);
    i.putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids);
    c.sendBroadcast(i);
  }
}
EOF

cat > $J/WidgetClickActivity.java <<'EOF'
package com.tarefas.casa;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

public class WidgetClickActivity extends Activity {
  @Override
  protected void onCreate(Bundle savedInstanceState) {
    super.onCreate(savedInstanceState);
    Intent i = getIntent();
    String done = i.getStringExtra("done_id");
    long ev = i.getLongExtra("ev_id", -1);
    if (done != null && !done.isEmpty()) {
      WidgetBridgePlugin.markDone(this, done);
    } else if (ev >= 0) {
      try {
        Intent c = new Intent(Intent.ACTION_VIEW, android.content.ContentUris.withAppendedId(android.provider.CalendarContract.Events.CONTENT_URI, ev));
        c.putExtra(android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME, i.getLongExtra("begin", 0));
        c.putExtra(android.provider.CalendarContract.EXTRA_EVENT_END_TIME, i.getLongExtra("end", 0));
        c.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        startActivity(c);
      } catch (Exception e) {}
    } else {
      Intent m = new Intent(this, MainActivity.class);
      m.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
      if (i.hasExtra("task_id")) m.putExtra("task_id", i.getStringExtra("task_id"));
      startActivity(m);
    }
    finish();
    overridePendingTransition(0, 0);
  }
}
EOF

cat > $J/TarefasWidget.java <<'EOF'
package com.tarefas.casa;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.widget.RemoteViews;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import org.json.JSONObject;

public class TarefasWidget extends AppWidgetProvider {
  @Override
  public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
    for (int id : ids) upd(c, m, id);
  }

  static void upd(Context c, AppWidgetManager m, int id) {
    RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget);
    Intent svc = new Intent(c, WidgetService.class);
    svc.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id);
    svc.setData(Uri.parse(svc.toUri(Intent.URI_INTENT_SCHEME)));
    v.setRemoteAdapter(R.id.wlist, svc);
    v.setEmptyView(R.id.wlist, R.id.wempty);

    String head = new SimpleDateFormat("EEEE, d 'de' MMMM", new Locale("pt", "BR")).format(new Date());
    head = head.substring(0, 1).toUpperCase() + head.substring(1);
    v.setTextViewText(R.id.whead, head);

    Intent open = new Intent(c, MainActivity.class);
    open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    PendingIntent po = PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    v.setOnClickPendingIntent(R.id.whead, po);
    v.setOnClickPendingIntent(R.id.wempty, po);

    Intent quick = new Intent(c, MainActivity.class);
    quick.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    quick.putExtra("quick", "1");
    v.setOnClickPendingIntent(R.id.wadd, PendingIntent.getActivity(c, 2, quick, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));

    Intent tpl = new Intent(c, WidgetClickActivity.class);
    v.setPendingIntentTemplate(R.id.wlist, PendingIntent.getActivity(c, 1, tpl, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE));

    m.updateAppWidget(id, v);
    m.notifyAppWidgetViewDataChanged(id, R.id.wlist);
  }
}
EOF

cat > $J/WidgetService.java <<'EOF'
package com.tarefas.casa;

import android.Manifest;
import android.content.ContentUris;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.provider.CalendarContract;
import android.view.View;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

public class WidgetService extends RemoteViewsService {
  @Override
  public RemoteViewsFactory onGetViewFactory(Intent intent) {
    return new Factory(getApplicationContext());
  }

  static final int DAYS = 14;
  static final int TASK = 0, EVENT = 1, EMPTY = 2, PERM = 3;
  static final int RED = Color.parseColor("#d63a3a"), ROT = Color.parseColor("#5b7fa6");

  static class Row {
    int kind, color, sort;
    boolean first, today;
    String day = "", title = "", sub = "", id = "";
    long evId = -1, begin, end;
  }

  static class Factory implements RemoteViewsService.RemoteViewsFactory {
    private final Context c;
    private List<Row> rows = new ArrayList<>();
    private final Locale br = new Locale("pt", "BR");

    Factory(Context c) { this.c = c; }

    @Override public void onCreate() {}
    @Override public void onDestroy() {}

    String ymd(Calendar k) { return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(k.getTime()); }
    String hm(long ms) { return new SimpleDateFormat("HH:mm", Locale.US).format(new java.util.Date(ms)); }

    @Override
    public void onDataSetChanged() {
      List<Row> out = new ArrayList<>();
      Calendar k = Calendar.getInstance();
      k.set(Calendar.HOUR_OF_DAY, 0); k.set(Calendar.MINUTE, 0); k.set(Calendar.SECOND, 0); k.set(Calendar.MILLISECOND, 0);
      long t0 = k.getTimeInMillis();
      String today = ymd(k);
      List<List<Row>> days = new ArrayList<>();
      List<String> keys = new ArrayList<>();
      Calendar kk = (Calendar) k.clone();
      for (int i = 0; i < DAYS; i++) { days.add(new ArrayList<Row>()); keys.add(ymd(kk)); kk.add(Calendar.DAY_OF_MONTH, 1); }
      long t1 = kk.getTimeInMillis();

      // Tarefas (vêm do app)
      try {
        JSONObject o = new JSONObject(c.getSharedPreferences("tarefas_widget", 0).getString("data", "{}"));
        JSONArray a = o.optJSONArray("tasks");
        if (a != null) for (int i = 0; i < a.length(); i++) {
          JSONObject t = a.getJSONObject(i);
          String due = t.optString("due");
          int idx = due.compareTo(today) < 0 ? 0 : keys.indexOf(due);
          if (idx < 0) continue;
          Row r = new Row();
          r.kind = TASK; r.id = t.optString("id"); r.title = t.optString("t");
          String tm = t.optString("tm");
          r.sub = (tm.isEmpty() ? "" : tm) + (t.optString("s").isEmpty() ? "" : (tm.isEmpty() ? "" : " · ") + t.optString("s"));
          r.color = t.optInt("rot", 0) == 1 ? ROT : RED;
          r.sort = tm.isEmpty() ? 1 : 2 + Integer.parseInt(tm.substring(0, 2)) * 60 + Integer.parseInt(tm.substring(3, 5));
          days.get(idx).add(r);
        }
      } catch (Exception e) {}

      // Eventos de todos os calendários visíveis do celular
      boolean perm = Build.VERSION.SDK_INT < 23 || c.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED;
      java.util.Map<Long, String> calName = new java.util.HashMap<>();
      java.util.Map<Long, Boolean> calOn = new java.util.HashMap<>();
      java.util.Map<Long, Integer> calCount = new java.util.HashMap<>();
      String diagErr = "";
      if (perm) {
        Cursor cc = null;
        try {
          cc = c.getContentResolver().query(CalendarContract.Calendars.CONTENT_URI,
              new String[]{CalendarContract.Calendars._ID, CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, CalendarContract.Calendars.VISIBLE, CalendarContract.Calendars.SYNC_EVENTS},
              null, null, null);
          while (cc != null && cc.moveToNext()) {
            long cid = cc.getLong(0);
            calName.put(cid, cc.getString(1) + " v" + cc.getInt(2) + "s" + cc.getInt(3));
            calOn.put(cid, cc.getInt(2) == 1 || cc.getInt(3) == 1);
            calCount.put(cid, 0);
          }
        } catch (Exception e) { diagErr += " cal:" + e.getClass().getSimpleName(); }
        finally { if (cc != null) cc.close(); }
      }
      if (perm) {
        Cursor cur = null;
        try {
          Uri.Builder b = CalendarContract.Instances.CONTENT_URI.buildUpon();
          ContentUris.appendId(b, t0 - 86400000L);
          ContentUris.appendId(b, t1 + 86400000L);
          String[] proj = {CalendarContract.Instances.EVENT_ID, CalendarContract.Instances.TITLE, CalendarContract.Instances.BEGIN,
              CalendarContract.Instances.END, CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.DISPLAY_COLOR,
              CalendarContract.Instances.SELF_ATTENDEE_STATUS, CalendarContract.Instances.STATUS, CalendarContract.Instances.CALENDAR_ID};
          cur = c.getContentResolver().query(b.build(), proj, null, null, CalendarContract.Instances.BEGIN + " ASC");
          SimpleDateFormat utc = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
          utc.setTimeZone(TimeZone.getTimeZone("UTC"));
          SimpleDateFormat loc = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
          while (cur != null && cur.moveToNext()) {
           try {
            long calId = cur.getLong(8);
            Boolean onCal = calOn.get(calId);
            if (onCal != null && !onCal) continue;
            calCount.put(calId, (calCount.containsKey(calId) ? calCount.get(calId) : 0) + 1);
            if (cur.getInt(6) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue;
            if (cur.getInt(7) == CalendarContract.Events.STATUS_CANCELED) continue;
            long be = cur.getLong(2), en = cur.getLong(3);
            boolean all = cur.getInt(4) == 1;
            String title = cur.getString(1);
            int col = cur.getInt(5) | 0xFF000000;
            for (int i = 0; i < DAYS; i++) {
              String d = keys.get(i);
              boolean on;
              if (all) {
                String sd = utc.format(new java.util.Date(be)), ed = utc.format(new java.util.Date(en - 1));
                on = d.compareTo(sd) >= 0 && d.compareTo(ed) <= 0;
              } else {
                Calendar ds = (Calendar) k.clone(); ds.add(Calendar.DAY_OF_MONTH, i);
                long s0 = ds.getTimeInMillis(); ds.add(Calendar.DAY_OF_MONTH, 1); long s1 = ds.getTimeInMillis();
                on = be < s1 && en > s0 || (be == en && be >= s0 && be < s1);
              }
              if (!on) continue;
              Row r = new Row();
              r.kind = EVENT; r.evId = cur.getLong(0); r.begin = be; r.end = en; r.color = col;
              r.title = title == null || title.isEmpty() ? "(sem título)" : title;
              if (all) { r.sub = ""; r.sort = 0; }
              else {
                boolean startsToday = loc.format(new java.util.Date(be)).equals(d);
                boolean endsToday = loc.format(new java.util.Date(en)).equals(d);
                r.sub = startsToday ? hm(be) + " – " + hm(en) : (endsToday ? "até " + hm(en) : "o dia todo");
                Calendar bc = Calendar.getInstance(); bc.setTimeInMillis(be);
                r.sort = startsToday ? 2 + bc.get(Calendar.HOUR_OF_DAY) * 60 + bc.get(Calendar.MINUTE) : 1;
              }
              days.get(i).add(r);
            }
           } catch (Exception e) { diagErr += " row:" + e.getClass().getSimpleName(); }
          }
        } catch (Exception e) { diagErr += " q:" + e.getClass().getSimpleName() + ":" + e.getMessage(); }
        finally { if (cur != null) cur.close(); }
      }

      SimpleDateFormat dow = new SimpleDateFormat("EEE", br);
      for (int i = 0; i < DAYS; i++) {
        List<Row> L = days.get(i);
        Collections.sort(L, (p, q) -> Integer.compare(p.sort, q.sort) != 0 ? Integer.compare(p.sort, q.sort) : Integer.compare(p.kind == EVENT ? 0 : 1, q.kind == EVENT ? 0 : 1));
        if (L.isEmpty() && i == 0) {
          Row r = new Row(); r.kind = EMPTY; r.title = "Nada para hoje 🎉"; r.color = Color.parseColor("#e8eaed"); L.add(r);
        }
        if (L.isEmpty()) continue;
        Calendar dd = (Calendar) k.clone(); dd.add(Calendar.DAY_OF_MONTH, i);
        String w = dow.format(dd.getTime()).replace(".", "");
        for (int j = 0; j < L.size(); j++) {
          Row r = L.get(j);
          r.first = j == 0; r.today = i == 0;
          r.day = w + "|" + dd.get(Calendar.DAY_OF_MONTH);
          out.add(r);
        }
      }
      if (!perm) {
        Row r = new Row(); r.kind = PERM; r.first = true; r.day = "|"; r.title = "Toque para mostrar a agenda"; r.sub = "Abra o app e permita ler o calendário"; r.color = Color.parseColor("#80868b");
        out.add(0, r);
      }
      rows = out;
    }

    @Override public int getCount() { return rows.size(); }

    @Override
    public RemoteViews getViewAt(int p) {
      RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget_item);
      if (p >= rows.size()) return v;
      Row r = rows.get(p);
      String[] d = r.day.split("\\|", -1);
      if (r.first) {
        v.setTextViewText(R.id.wdow, d.length > 0 ? d[0] : "");
        v.setTextViewText(R.id.wdnum, d.length > 1 ? d[1] : "");
        v.setInt(R.id.wdnum, "setBackgroundResource", r.today ? R.drawable.widget_today : 0);
        v.setTextColor(R.id.wdnum, r.today ? Color.WHITE : Color.parseColor("#1f1f1f"));
        v.setTextColor(R.id.wdow, r.today ? Color.parseColor("#0b57d0") : Color.parseColor("#5f6368"));
        v.setViewPadding(R.id.wroot, 0, p == 0 ? 0 : (int) (10 * c.getResources().getDisplayMetrics().density), 0, 0);
      } else {
        v.setTextViewText(R.id.wdow, "");
        v.setTextViewText(R.id.wdnum, "");
        v.setInt(R.id.wdnum, "setBackgroundResource", 0);
        v.setViewPadding(R.id.wroot, 0, 0, 0, 0);
      }
      // Cores claras (ex.: amarelo): cor mais forte e texto preto
      int col = r.color;
      double lum = (0.299 * Color.red(col) + 0.587 * Color.green(col) + 0.114 * Color.blue(col)) / 255.0;
      boolean light = r.kind != EMPTY && lum > 0.62;
      if (light) col = Color.rgb((int) (Color.red(col) * 0.9), (int) (Color.green(col) * 0.84), (int) (Color.blue(col) * 0.6));
      v.setInt(R.id.wpbg, "setColorFilter", col);
      v.setTextViewText(R.id.wt, r.title);
      v.setTextColor(R.id.wt, r.kind == EMPTY ? Color.parseColor("#5f6368") : light ? Color.parseColor("#1f1f1f") : Color.WHITE);
      v.setTextColor(R.id.wdone, light ? Color.parseColor("#1f1f1f") : Color.WHITE);
      v.setTextViewText(R.id.ws, r.sub);
      v.setTextColor(R.id.ws, r.kind == EMPTY ? Color.parseColor("#5f6368") : light ? Color.parseColor("#3c3c3c") : Color.parseColor("#e6ffffff"));
      v.setViewVisibility(R.id.ws, r.sub.isEmpty() ? View.GONE : View.VISIBLE);
      Intent open = new Intent();
      if (r.kind == TASK) open.putExtra("task_id", r.id);
      if (r.kind == EVENT) { open.putExtra("ev_id", r.evId); open.putExtra("begin", r.begin); open.putExtra("end", r.end); }
      v.setOnClickFillInIntent(R.id.wpill, open);
      if (r.kind == TASK) {
        v.setViewVisibility(R.id.wdone, View.VISIBLE);
        Intent done = new Intent();
        done.putExtra("done_id", r.id);
        v.setOnClickFillInIntent(R.id.wdone, done);
      } else {
        v.setViewVisibility(R.id.wdone, View.GONE);
      }
      return v;
    }

    @Override public RemoteViews getLoadingView() { return null; }
    @Override public int getViewTypeCount() { return 1; }
    @Override public long getItemId(int p) { return p; }
    @Override public boolean hasStableIds() { return false; }
  }
}
EOF

cat > $R/layout/widget.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:background="@drawable/widget_bg"
    android:paddingStart="10dp"
    android:paddingEnd="10dp"
    android:paddingTop="12dp"
    android:paddingBottom="6dp">
    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:gravity="center_vertical"
        android:paddingStart="6dp"
        android:paddingBottom="8dp">
        <TextView
            android:id="@+id/whead"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:text="Agenda"
            android:textColor="#1f1f1f"
            android:textSize="17sp"
            android:fontFamily="sans-serif-medium" />
        <TextView
            android:id="@+id/wadd"
            android:layout_width="36dp"
            android:layout_height="36dp"
            android:gravity="center"
            android:text="+"
            android:textColor="#ffffff"
            android:textSize="22sp"
            android:background="@drawable/widget_add" />
    </LinearLayout>
    <ListView
        android:id="@+id/wlist"
        android:layout_width="match_parent"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:divider="@null"
        android:dividerHeight="0dp"
        android:scrollbars="none" />
    <TextView
        android:id="@+id/wempty"
        android:layout_width="match_parent"
        android:layout_height="match_parent"
        android:gravity="center"
        android:text="Carregando…"
        android:textColor="#5f6368"
        android:textSize="14sp" />
</LinearLayout>
EOF

cat > $R/layout/widget_item.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/wroot"
    android:layout_width="match_parent"
    android:layout_height="wrap_content"
    android:orientation="horizontal">
    <LinearLayout
        android:layout_width="44dp"
        android:layout_height="wrap_content"
        android:orientation="vertical"
        android:gravity="center_horizontal">
        <TextView
            android:id="@+id/wdow"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:textColor="#5f6368"
            android:textSize="11sp" />
        <TextView
            android:id="@+id/wdnum"
            android:layout_width="30dp"
            android:layout_height="30dp"
            android:gravity="center"
            android:textColor="#1f1f1f"
            android:textSize="17sp"
            android:fontFamily="sans-serif-medium" />
    </LinearLayout>
    <FrameLayout
        android:id="@+id/wpill"
        android:layout_width="0dp"
        android:layout_height="wrap_content"
        android:layout_weight="1"
        android:layout_marginTop="2dp"
        android:layout_marginBottom="2dp">
        <ImageView
            android:id="@+id/wpbg"
            android:layout_width="match_parent"
            android:layout_height="match_parent"
            android:scaleType="fitXY"
            android:src="@drawable/widget_pill" />
        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:orientation="horizontal"
            android:gravity="center_vertical"
            android:minHeight="36dp"
            android:paddingStart="10dp"
            android:paddingEnd="4dp"
            android:paddingTop="5dp"
            android:paddingBottom="5dp">
            <LinearLayout
                android:layout_width="0dp"
                android:layout_height="wrap_content"
                android:layout_weight="1"
                android:orientation="vertical">
                <TextView
                    android:id="@+id/wt"
                    android:layout_width="match_parent"
                    android:layout_height="wrap_content"
                    android:textColor="#ffffff"
                    android:textSize="13sp"
                    android:fontFamily="sans-serif-medium"
                    android:maxLines="2"
                    android:ellipsize="end" />
                <TextView
                    android:id="@+id/ws"
                    android:layout_width="match_parent"
                    android:layout_height="wrap_content"
                    android:textColor="#e6ffffff"
                    android:textSize="11.5sp"
                    android:maxLines="1"
                    android:ellipsize="end" />
            </LinearLayout>
            <TextView
                android:id="@+id/wdone"
                android:layout_width="34dp"
                android:layout_height="34dp"
                android:gravity="center"
                android:text="○"
                android:textColor="#ffffff"
                android:textSize="22sp" />
        </LinearLayout>
    </FrameLayout>
</LinearLayout>
EOF

cat > $R/drawable/widget_bg.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <solid android:color="#FFFFFF" />
    <corners android:radius="24dp" />
</shape>
EOF

cat > $R/drawable/widget_pill.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <solid android:color="#FFFFFF" />
    <corners android:radius="8dp" />
</shape>
EOF

cat > $R/drawable/widget_today.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="oval">
    <solid android:color="#0b57d0" />
</shape>
EOF

cat > $R/drawable/widget_add.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="oval">
    <solid android:color="#0b57d0" />
</shape>
EOF

cat > $R/xml/widget_info.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="250dp"
    android:minHeight="110dp"
    android:minResizeWidth="180dp"
    android:minResizeHeight="110dp"
    android:resizeMode="horizontal|vertical"
    android:updatePeriodMillis="1800000"
    android:initialLayout="@layout/widget"
    android:widgetCategory="home_screen"
    android:description="@string/widget_desc" />
EOF

cat > $R/xml/shortcuts.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shortcuts xmlns:android="http://schemas.android.com/apk/res/android">
    <shortcut
        android:shortcutId="add"
        android:enabled="true"
        android:shortcutShortLabel="@string/sc_add"
        android:shortcutLongLabel="@string/sc_add_long">
        <intent
            android:action="android.intent.action.VIEW"
            android:targetPackage="com.tarefas.casa"
            android:targetClass="com.tarefas.casa.MainActivity">
            <extra android:name="quick" android:value="1" />
        </intent>
    </shortcut>
</shortcuts>
EOF

cat > $R/values/widget_strings.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="widget_desc">Agenda e tarefas dos próximos 14 dias</string>
    <string name="sc_add">Anotar</string>
    <string name="sc_add_long">Anotar nova tarefa</string>
</resources>
EOF

M=android/app/src/main/AndroidManifest.xml
# ler a agenda do celular (todos os calendários sincronizados)
sed -i 's#<application#<uses-permission android:name="android.permission.READ_CALENDAR"/><application#' $M
# widget, serviço e atividade de clique
sed -i 's#</application>#<receiver android:name=".TarefasWidget" android:exported="true"><intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter><meta-data android:name="android.appwidget.provider" android:resource="@xml/widget_info"/></receiver><service android:name=".WidgetService" android:permission="android.permission.BIND_REMOTEVIEWS" android:exported="false"/><activity android:name=".WidgetClickActivity" android:theme="@android:style/Theme.NoDisplay" android:excludeFromRecents="true" android:exported="false"/></application>#' $M
# atalho do ícone (pressionar e segurar o ícone do app)
perl -0pi -e 's#</intent-filter>#</intent-filter><meta-data android:name="android.app.shortcuts" android:resource="\@xml/shortcuts"/>#' $M
grep -q "TarefasWidget" $M
grep -q "android.app.shortcuts" $M
grep -q "READ_CALENDAR" $M
echo "Widget, atalho e botão Feito criados"
