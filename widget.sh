#!/bin/bash
# Cria o widget nativo, o atalho do ícone e o botão "Feito" dentro do projeto gerado pelo Capacitor
set -e
J=android/app/src/main/java/com/tarefas/casa
R=android/app/src/main/res
mkdir -p $J $R/layout $R/xml $R/drawable $R/values $R/values-night

cat > $J/MainActivity.java <<'EOF'
package com.tarefas.casa;

import android.Manifest;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.app.StatusBarManager;
import android.content.ComponentName;
import android.content.SharedPreferences;
import android.graphics.drawable.Icon;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
  @Override
  public void onCreate(Bundle savedInstanceState) {
    registerPlugin(WidgetBridgePlugin.class);
    super.onCreate(savedInstanceState);
    handle(getIntent());
    offerTile();
    if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(Manifest.permission.READ_CALENDAR) != PackageManager.PERMISSION_GRANTED) {
      requestPermissions(new String[]{Manifest.permission.READ_CALENDAR}, 77);
    }
  }

  private void offerTile() {
    if (Build.VERSION.SDK_INT < 33) return;
    SharedPreferences sp = getSharedPreferences("tarefas_widget", 0);
    if (sp.getBoolean("tile_offered", false)) return;
    sp.edit().putBoolean("tile_offered", true).apply();
    try {
      StatusBarManager sb = (StatusBarManager) getSystemService(Context.STATUS_BAR_SERVICE);
      sb.requestAddTileService(new ComponentName(this, QuickTileService.class), "Anotar", Icon.createWithResource(this, R.drawable.ic_tile), getMainExecutor(), r -> {});
    } catch (Exception e) {}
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
    } else if (i.hasExtra("day")) {
      WidgetBridgePlugin.setPending(this, "__day:" + i.getStringExtra("day"));
      i.removeExtra("day");
    } else if (i.hasExtra("quick")) {
      WidgetBridgePlugin.setPending(this, "__quick");
      i.removeExtra("quick");
    }
  }
}
EOF

cat > $J/QuickTileService.java <<'EOF'
package com.tarefas.casa;

import android.app.PendingIntent;
import android.content.Intent;
import android.os.Build;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

public class QuickTileService extends TileService {
  @Override
  public void onStartListening() {
    Tile t = getQsTile();
    if (t == null) return;
    t.setState(Tile.STATE_INACTIVE);
    t.updateTile();
  }

  @Override
  public void onClick() {
    Intent i = new Intent(this, MainActivity.class);
    i.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    i.putExtra("quick", "1");
    if (Build.VERSION.SDK_INT >= 34) {
      startActivityAndCollapse(PendingIntent.getActivity(this, 4, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
    } else {
      startActivityAndCollapse(i);
    }
  }
}
EOF

cat > $R/drawable/ic_tile.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF" android:pathData="M19,13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z" />
</vector>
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
  public void dayEvents(PluginCall call) {
    JSObject o = new JSObject();
    JSArray arr = new JSArray();
    try {
      java.util.Date dd = new java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).parse(call.getString("day", ""));
      java.util.Calendar k = java.util.Calendar.getInstance();
      k.setTime(dd);
      k.set(java.util.Calendar.HOUR_OF_DAY, 0); k.set(java.util.Calendar.MINUTE, 0); k.set(java.util.Calendar.SECOND, 0); k.set(java.util.Calendar.MILLISECOND, 0);
      java.util.List<java.util.List<WidgetService.Row>> days = WidgetService.collect(getContext(), k, 1);
      for (WidgetService.Row r : days.get(0)) {
        if (r.kind != WidgetService.EVENT) continue;
        JSObject e = new JSObject();
        e.put("title", r.title);
        e.put("evId", r.evId);
        e.put("begin", r.begin);
        e.put("end", r.end);
        e.put("allDay", r.sort == 0 || "o dia todo".equals(r.sub));
        e.put("color", String.format("#%06X", 0xFFFFFF & WidgetService.strong(r.color)));
        arr.put(e);
      }
    } catch (Exception e) {}
    o.put("events", arr);
    call.resolve(o);
  }

  @PluginMethod
  public void openEvent(PluginCall call) {
    try {
      Intent i = new Intent(Intent.ACTION_VIEW, android.content.ContentUris.withAppendedId(android.provider.CalendarContract.Events.CONTENT_URI, call.getLong("evId")));
      i.putExtra(android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME, call.getLong("begin"));
      i.putExtra(android.provider.CalendarContract.EXTRA_EVENT_END_TIME, call.getLong("end"));
      i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
      getContext().startActivity(i);
    } catch (Exception e) {}
    call.resolve();
  }

  // Liga ou desliga o aviso "agora" na barra de notificações. Sem "on", só responde como está.
  @PluginMethod
  public void agora(PluginCall call) {
    Boolean on = call.getBoolean("on");
    if (on != null) AgoraNotif.setOn(getContext(), on);
    JSObject o = new JSObject();
    o.put("on", AgoraNotif.isOn(getContext()));
    call.resolve(o);
  }

  // Pede ao celular para pôr o widget Agora na tela inicial (Android 8 ou mais novo)
  @PluginMethod
  public void pinAgora(PluginCall call) {
    boolean ok = false;
    try {
      if (android.os.Build.VERSION.SDK_INT >= 26)
        ok = AppWidgetManager.getInstance(getContext()).requestPinAppWidget(new ComponentName(getContext(), AgoraWidget.class), null, null);
    } catch (Exception e) {}
    JSObject o = new JSObject();
    o.put("ok", ok);
    call.resolve(o);
  }

  @PluginMethod
  public void minimize(PluginCall call) {
    getActivity().moveTaskToBack(true);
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
    try { MonthWidget.refreshAll(c); } catch (Exception e) {}
    try { AgoraNotif.update(c); } catch (Exception e) {}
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

cat > $J/AgoraNotif.java <<'EOF'
package com.tarefas.casa;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

// Aviso silencioso na barra de notificações com a tarefa ou o evento da vez: Feito, Pular ou arrastar para descartar.
public class AgoraNotif extends BroadcastReceiver {
  static final String CHANNEL = "agora", ON = "agora_on", SKIP = "agora_skip", QUIET = "agora_quiet";
  static final String A_DONE = "com.tarefas.casa.AGORA_DONE", A_SKIP = "com.tarefas.casa.AGORA_SKIP", A_SWIPE = "com.tarefas.casa.AGORA_SWIPE", A_TICK = "com.tarefas.casa.AGORA_TICK";
  static final int NID = 777001;
  static final long MIN = 60000L, HOUR = 60 * MIN;

  static SharedPreferences prefs(Context c) { return c.getSharedPreferences(WidgetBridgePlugin.PREFS, 0); }
  static boolean isOn(Context c) { return prefs(c).getBoolean(ON, false); }
  static NotificationManager nm(Context c) { return (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE); }

  static void setOn(Context c, boolean on) {
    prefs(c).edit().putBoolean(ON, on).remove(QUIET).remove(SKIP).apply();
    update(c);
  }

  static Calendar midnight(long now) {
    Calendar k = Calendar.getInstance();
    k.setTimeInMillis(now);
    k.set(Calendar.HOUR_OF_DAY, 0); k.set(Calendar.MINUTE, 0); k.set(Calendar.SECOND, 0); k.set(Calendar.MILLISECOND, 0);
    return k;
  }

  // Início em ms, ou -1 quando não tem hora marcada
  static long startOf(WidgetService.Row r, long now) {
    if (r.kind == WidgetService.EVENT) return r.sort == 0 ? -1 : r.begin;
    if (r.sort < 2) return -1;
    Calendar k = midnight(now);
    k.set(Calendar.HOUR_OF_DAY, (r.sort - 2) / 60); k.set(Calendar.MINUTE, (r.sort - 2) % 60);
    return k.getTimeInMillis();
  }

  static String keyOf(WidgetService.Row r) { return r.kind == WidgetService.TASK ? r.id : "ev" + r.evId + "@" + r.begin; }

  static boolean isLater(WidgetService.Row r, int hour) { return "n".equals(r.part) ? hour < 18 : "t".equals(r.part) && hour < 12; }

  // Em ordem: o que está na hora, o que começa em até 1 hora, tarefas sem hora (as do período de agora antes), o que vem mais tarde.
  // Com quiet (a pessoa descartou há pouco), só volta o que está na hora.
  static List<WidgetService.Row> queue(List<WidgetService.Row> rows, long now, Set<String> skip, boolean quiet) {
    List<WidgetService.Row> out = new ArrayList<>();
    int hour = (int) ((now - midnight(now).getTimeInMillis()) / HOUR);
    for (int pass = 0; pass < (quiet ? 1 : 5); pass++) {
      for (WidgetService.Row r : rows) {
        if (r.kind != WidgetService.TASK && r.kind != WidgetService.EVENT) continue;
        if (skip.contains(keyOf(r)) || out.contains(r)) continue;
        boolean task = r.kind == WidgetService.TASK;
        long at = startOf(r, now);
        if (at < 0 && !task) continue;                       // eventos do dia todo não entram
        if (!task && (r.end <= now || at < now - 10 * MIN)) continue; // evento que já começou há mais de 10 min
        int rank = at < 0 ? (isLater(r, hour) ? 3 : 2) : at <= now + 10 * MIN ? 0 : at <= now + HOUR ? 1 : 4;
        if (rank == pass) out.add(r);
      }
    }
    return out;
  }

  static Set<String> skips(Context c, String today) {
    Set<String> s = new HashSet<>();
    String[] p = prefs(c).getString(SKIP, "").split("\n");
    if (p.length > 0 && p[0].equals(today)) for (int i = 1; i < p.length; i++) s.add(p[i]);
    return s;
  }

  static void skip(Context c, String key) {
    if (key == null || key.isEmpty()) return;
    String today = WidgetService.ymd(Calendar.getInstance());
    Set<String> s = skips(c, today);
    s.add(key);
    StringBuilder b = new StringBuilder(today);
    for (String k : s) b.append("\n").append(k);
    prefs(c).edit().putString(SKIP, b.toString()).apply();
  }

  static void update(Context c) {
    boolean on = isOn(c), widget = AgoraWidget.refreshAll(c);
    if (!on) nm(c).cancel(NID);
    if (!on && !widget) { schedule(c, 0); return; }
    long now = System.currentTimeMillis(), quiet = prefs(c).getLong(QUIET, 0);
    List<WidgetService.Row> rows = WidgetService.collect(c, midnight(now), 1, true).get(0);
    if (!on) { schedule(c, nextTick(rows, now, 0)); return; }
    List<WidgetService.Row> q = queue(rows, now, skips(c, WidgetService.ymd(Calendar.getInstance())), quiet > now);
    if (q.isEmpty()) nm(c).cancel(NID); else show(c, q, now);
    schedule(c, nextTick(rows, now, quiet));
  }

  // Quando olhar de novo: na próxima mudança de hora de algo, no fim da pausa, ou em 1 hora
  static long nextTick(List<WidgetService.Row> rows, long now, long quiet) {
    Calendar tomorrow = midnight(now);
    tomorrow.add(Calendar.DAY_OF_MONTH, 1);
    long t = Math.min(now + HOUR, tomorrow.getTimeInMillis());
    if (quiet > now) t = Math.min(t, quiet);
    for (WidgetService.Row r : rows) {
      long at = startOf(r, now);
      if (at < 0) continue;
      for (long x : new long[]{at - HOUR, at - 10 * MIN, at, at + 10 * MIN, r.end}) if (x > now) t = Math.min(t, x);
    }
    return Math.max(t, now + MIN);
  }

  static void schedule(Context c, long at) {
    AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
    PendingIntent pi = act(c, A_TICK, "");
    if (at == 0) am.cancel(pi);
    else if (Build.VERSION.SDK_INT < 23) am.set(AlarmManager.RTC_WAKEUP, at + 1000, pi);
    else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at + 1000, pi);
  }

  static PendingIntent act(Context c, String action, String key) {
    Intent i = new Intent(c, AgoraNotif.class).setAction(action).putExtra("key", key);
    if (!key.isEmpty()) i.setData(Uri.fromParts("agora", key, null));
    return PendingIntent.getBroadcast(c, 21, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
  }

  static String when(WidgetService.Row r, long now) {
    long at = startOf(r, now);
    if (at >= 0) return r.kind == WidgetService.EVENT ? r.sub : "Às " + r.sub;
    String part = "m".equals(r.part) ? "De manhã" : "t".equals(r.part) ? "À tarde" : "n".equals(r.part) ? "À noite" : "Hoje";
    return r.sub.isEmpty() ? part : r.sub.startsWith("Atrasada") ? r.sub : part + " · " + r.sub;
  }

  static void show(Context c, List<WidgetService.Row> q, long now) {
    WidgetService.Row r = q.get(0);
    boolean task = r.kind == WidgetService.TASK;
    String key = keyOf(r), next = q.size() > 1 ? "Depois: " + q.get(1).title : null;
    if (Build.VERSION.SDK_INT >= 26) {
      NotificationChannel ch = new NotificationChannel(CHANNEL, "Agora", NotificationManager.IMPORTANCE_LOW);
      ch.setDescription("A próxima tarefa ou evento, sem som");
      ch.setShowBadge(false);
      nm(c).createNotificationChannel(ch);
    }
    Intent open = new Intent(c, WidgetClickActivity.class).setData(Uri.fromParts("agora", key, null));
    if (task) open.putExtra("task_id", r.id);
    else { open.putExtra("ev_id", r.evId); open.putExtra("begin", r.begin); open.putExtra("end", r.end); }
    Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, CHANNEL) : new Notification.Builder(c);
    String line = when(r, now);
    b.setSmallIcon(R.drawable.ic_agora).setContentTitle(r.title).setContentText(line)
        .setStyle(new Notification.BigTextStyle().bigText(next == null ? line : line + "\n" + next))
        .setOnlyAlertOnce(true).setShowWhen(false).setAutoCancel(false)
        .setCategory(Notification.CATEGORY_REMINDER).setVisibility(Notification.VISIBILITY_PRIVATE)
        .setContentIntent(PendingIntent.getActivity(c, 22, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE))
        .setDeleteIntent(act(c, A_SWIPE, key));
    if (task) b.addAction(new Notification.Action.Builder(0, "Feito", act(c, A_DONE, key)).build());
    b.addAction(new Notification.Action.Builder(0, task ? "Pular hoje" : "Já vi", act(c, A_SKIP, key)).build());
    nm(c).notify(NID, b.build());
  }

  @Override
  public void onReceive(Context c, Intent i) {
    String a = i.getAction(), key = i.getStringExtra("key");
    if (A_DONE.equals(a) || A_SKIP.equals(a)) prefs(c).edit().remove(QUIET).apply(); // tocou num botão: mostra logo o próximo
    if (A_DONE.equals(a)) { WidgetBridgePlugin.markDone(c, key); return; } // markDone já chama update
    if (A_SKIP.equals(a)) skip(c, key);
    if (A_SWIPE.equals(a)) { // descartou: este não volta hoje, e os outros esperam 1 hora, a não ser que chegue a hora de um
      skip(c, key);
      prefs(c).edit().putLong(QUIET, System.currentTimeMillis() + HOUR).apply();
    }
    update(c);
  }
}
EOF

cat > $R/drawable/ic_agora.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF" android:pathData="M9,16.2L4.8,12l-1.4,1.4L9,19 21,7l-1.4,-1.4z" />
</vector>
EOF

cat > $J/AgoraWidget.java <<'EOF'
package com.tarefas.casa;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.view.View;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

// Widget "Agora": a tarefa ou o evento da vez em destaque, com Feito, e embaixo o resto de hoje e amanhã.
public class AgoraWidget extends AppWidgetProvider {
  static class Plan { WidgetService.Row lead; List<WidgetService.Row> rest = new ArrayList<>(); }

  // Mesma ordem do aviso da barra. O que foi pulado lá fica por último aqui, em vez de sumir.
  static Plan plan(List<WidgetService.Row> today, List<WidgetService.Row> tomorrow, long now, Set<String> skip) {
    Plan p = new Plan();
    List<WidgetService.Row> q = AgoraNotif.queue(today, now, skip, false);
    if (!q.isEmpty()) p.lead = q.get(0);
    for (WidgetService.Row r : today) // evento em andamento
      if (r.kind == WidgetService.EVENT && r.sort != 0 && r != p.lead && !q.contains(r) && r.begin <= now && r.end > now) { r.sub = "Agora, até " + WidgetService.hm(r.end); p.rest.add(r); }
    for (int i = 1; i < q.size(); i++) p.rest.add(label(q.get(i), now));
    for (WidgetService.Row r : AgoraNotif.queue(today, now, new HashSet<String>(), false)) if (!q.contains(r) && !p.rest.contains(r)) p.rest.add(label(r, now));
    for (WidgetService.Row r : today) if (r.kind == WidgetService.EVENT && r.sort == 0) { r.sub = "Hoje, o dia todo"; p.rest.add(r); }
    for (WidgetService.Row r : tomorrow) {
      if (r.kind != WidgetService.TASK && r.kind != WidgetService.EVENT) continue;
      r.sub = r.sub.isEmpty() ? "Amanhã" : "Amanhã, " + r.sub;
      p.rest.add(r);
    }
    return p;
  }

  static WidgetService.Row label(WidgetService.Row r, long now) { r.sub = AgoraNotif.when(r, now); return r; }

  static Plan load(Context c) {
    long now = System.currentTimeMillis();
    List<List<WidgetService.Row>> d = WidgetService.collect(c, AgoraNotif.midnight(now), 2, true);
    return plan(d.get(0), d.get(1), now, AgoraNotif.skips(c, WidgetService.ymd(Calendar.getInstance())));
  }

  static int[] ids(Context c) { return AppWidgetManager.getInstance(c).getAppWidgetIds(new ComponentName(c, AgoraWidget.class)); }

  // Diz se há algum na tela
  static boolean refreshAll(Context c) {
    int[] ids = ids(c);
    if (ids == null || ids.length == 0) return false;
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    Plan p = load(c);
    for (int id : ids) upd(c, m, id, p);
    return true;
  }

  @Override
  public void onUpdate(Context c, AppWidgetManager m, int[] ids) { AgoraNotif.update(c); }

  @Override
  public void onDisabled(Context c) { AgoraNotif.update(c); }

  static void upd(Context c, AppWidgetManager m, int id, Plan p) {
    RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget_agora);
    WidgetService.Row r = p.lead;
    boolean task = r != null && r.kind == WidgetService.TASK;
    v.setTextViewText(R.id.agwhen, r == null ? "Agora" : r.kind == WidgetService.EVENT && r.begin <= System.currentTimeMillis() ? "Agora, até " + WidgetService.hm(r.end) : AgoraNotif.when(r, System.currentTimeMillis()));
    v.setTextViewText(R.id.agtitle, r == null ? "Tudo feito por hoje" : r.title);
    v.setViewVisibility(R.id.agdone, task ? View.VISIBLE : View.GONE);
    int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
    Intent open;
    if (r == null) open = new Intent(c, MainActivity.class).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    else {
      open = new Intent(c, WidgetClickActivity.class).setData(Uri.fromParts("agora", AgoraNotif.keyOf(r), null));
      if (task) open.putExtra("task_id", r.id);
      else { open.putExtra("ev_id", r.evId); open.putExtra("begin", r.begin); open.putExtra("end", r.end); }
    }
    v.setOnClickPendingIntent(R.id.aghero, PendingIntent.getActivity(c, 23, open, flags));
    if (task) v.setOnClickPendingIntent(R.id.agdone, AgoraNotif.act(c, AgoraNotif.A_DONE, r.id));
    v.setOnClickPendingIntent(R.id.agref, TarefasWidget.refreshPi(c));
    Intent quick = new Intent(c, MainActivity.class).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP).putExtra("quick", "1");
    v.setOnClickPendingIntent(R.id.agadd, PendingIntent.getActivity(c, 2, quick, flags));

    Intent svc = new Intent(c, Service.class).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id);
    svc.setData(Uri.parse(svc.toUri(Intent.URI_INTENT_SCHEME)));
    v.setRemoteAdapter(R.id.aglist, svc);
    v.setPendingIntentTemplate(R.id.aglist, PendingIntent.getActivity(c, 1, new Intent(c, WidgetClickActivity.class), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE));
    m.updateAppWidget(id, v);
    m.notifyAppWidgetViewDataChanged(id, R.id.aglist);
  }

  public static class Service extends RemoteViewsService {
    @Override
    public RemoteViewsFactory onGetViewFactory(Intent i) {
      final Context c = getApplicationContext();
      return new RemoteViewsFactory() {
        private List<WidgetService.Row> rows = new ArrayList<>();
        @Override public void onCreate() {}
        @Override public void onDestroy() {}
        @Override public void onDataSetChanged() { rows = load(c).rest; }
        @Override public int getCount() { return rows.size(); }
        @Override public RemoteViews getViewAt(int p) { return p < rows.size() ? WidgetService.render(c, rows.get(p), p, false) : new RemoteViews(c.getPackageName(), R.layout.widget_item); }
        @Override public RemoteViews getLoadingView() { return null; }
        @Override public int getViewTypeCount() { return 1; }
        @Override public long getItemId(int p) { return p; }
        @Override public boolean hasStableIds() { return false; }
      };
    }
  }
}
EOF

cat > $R/layout/widget_agora.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:background="@drawable/widget_bg"
    android:paddingStart="12dp"
    android:paddingEnd="12dp"
    android:paddingTop="10dp"
    android:paddingBottom="6dp">
    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:gravity="center_vertical"
        android:paddingStart="4dp">
        <TextView
            android:id="@+id/agwhen"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:text="Agora"
            android:maxLines="1"
            android:ellipsize="end"
            android:textColor="@color/w_accent"
            android:textSize="14sp"
            android:fontFamily="sans-serif-medium" />
        <TextView
            android:id="@+id/agref"
            android:layout_width="36dp"
            android:layout_height="36dp"
            android:layout_marginEnd="4dp"
            android:gravity="center"
            android:contentDescription="Atualizar"
            android:text="↻"
            android:textColor="@color/w_icon"
            android:textSize="22sp" />
        <TextView
            android:id="@+id/agadd"
            android:layout_width="36dp"
            android:layout_height="36dp"
            android:gravity="center"
            android:contentDescription="Anotar"
            android:text="+"
            android:textColor="#ffffff"
            android:textSize="22sp"
            android:background="@drawable/widget_add" />
    </LinearLayout>
    <LinearLayout
        android:id="@+id/aghero"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:gravity="center_vertical"
        android:minHeight="44dp"
        android:paddingStart="4dp"
        android:paddingBottom="8dp">
        <TextView
            android:id="@+id/agtitle"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:text="Carregando…"
            android:maxLines="2"
            android:ellipsize="end"
            android:textColor="@color/w_text"
            android:textSize="20sp"
            android:textStyle="bold" />
        <TextView
            android:id="@+id/agdone"
            android:layout_width="wrap_content"
            android:layout_height="40dp"
            android:layout_marginStart="10dp"
            android:paddingStart="18dp"
            android:paddingEnd="18dp"
            android:gravity="center"
            android:text="Feito"
            android:textColor="@color/w_onaccent"
            android:textSize="15sp"
            android:fontFamily="sans-serif-medium"
            android:background="@drawable/widget_feito"
            android:visibility="gone" />
    </LinearLayout>
    <ListView
        android:id="@+id/aglist"
        android:layout_width="match_parent"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:divider="@null"
        android:dividerHeight="0dp"
        android:scrollbars="none" />
</LinearLayout>
EOF

cat > $R/drawable/widget_feito.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <solid android:color="@color/w_accent" />
    <corners android:radius="20dp" />
</shape>
EOF

cat > $R/xml/widget_agora_info.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="250dp"
    android:minHeight="180dp"
    android:minResizeWidth="180dp"
    android:minResizeHeight="110dp"
    android:resizeMode="horizontal|vertical"
    android:updatePeriodMillis="1800000"
    android:initialLayout="@layout/widget_agora"
    android:widgetCategory="home_screen"
    android:description="@string/widget_agora_desc" />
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
  static final String REFRESH = "com.tarefas.casa.REFRESH";

  @Override
  public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
    for (int id : ids) upd(c, m, id);
  }

  @Override
  public void onReceive(Context c, Intent i) {
    super.onReceive(c, i);
    if (REFRESH.equals(i.getAction())) {
      WidgetBridgePlugin.refresh(c);
      android.widget.Toast.makeText(c, "Atualizado", android.widget.Toast.LENGTH_SHORT).show();
    }
  }

  static PendingIntent refreshPi(Context c) {
    Intent r = new Intent(c, TarefasWidget.class);
    r.setAction(REFRESH);
    return PendingIntent.getBroadcast(c, 9, r, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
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
    v.setOnClickPendingIntent(R.id.wref, refreshPi(c));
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
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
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
    String day = "", title = "", sub = "", id = "", part = "";
    long evId = -1, begin, end;
  }

  static String ymd(Calendar k) { return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(k.getTime()); }
  static String hm(long ms) { return new SimpleDateFormat("HH:mm", Locale.US).format(new java.util.Date(ms)); }

  static boolean hasPerm(Context c) {
    return Build.VERSION.SDK_INT < 23 || c.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED;
  }

  // Cor clara (ex.: amarelo)? Então fica mais forte e o texto vai em preto.
  static boolean isLight(int col) {
    return (0.299 * Color.red(col) + 0.587 * Color.green(col) + 0.114 * Color.blue(col)) / 255.0 > 0.62;
  }
  static int tc(Context c, int res) { return androidx.core.content.ContextCompat.getColor(c, res); }
  static int strong(int col) {
    return isLight(col) ? Color.rgb((int) (Color.red(col) * 0.9), (int) (Color.green(col) * 0.84), (int) (Color.blue(col) * 0.6)) : col;
  }

  // Junta tarefas (vindas do app) e eventos (de todos os calendários sincronizados) para n dias a partir de k (00:00).
  static List<List<Row>> collect(Context c, Calendar k, int n) { return collect(c, k, n, false); }

  // live = visão "agora" (widget de agenda): eventos já encerrados há mais de 2h somem; tarefas com horário vencido há mais de 2h vão para o grupo das atrasadas.
  static List<List<Row>> collect(Context c, Calendar k, int n, boolean live) {
    List<List<Row>> days = new ArrayList<>();
    List<String> keys = new ArrayList<>();
    Calendar kk = (Calendar) k.clone();
    for (int i = 0; i < n; i++) { days.add(new ArrayList<Row>()); keys.add(ymd(kk)); kk.add(Calendar.DAY_OF_MONTH, 1); }
    long t0 = k.getTimeInMillis(), t1 = kk.getTimeInMillis();
    Calendar now = Calendar.getInstance();
    String today = ymd(now);
    int todayIdx = keys.indexOf(today);

    try {
      JSONObject o = new JSONObject(c.getSharedPreferences("tarefas_widget", 0).getString("data", "{}"));
      JSONArray a = o.optJSONArray("tasks");
      if (a != null) for (int i = 0; i < a.length(); i++) {
        try {
          JSONObject t = a.getJSONObject(i);
          String due = t.optString("due");
          int idx = due.compareTo(today) < 0 ? todayIdx : keys.indexOf(due);
          if (idx < 0) continue;
          Row r = new Row();
          r.kind = TASK; r.id = t.optString("id"); r.title = t.optString("t"); r.part = t.optString("p");
          String tm = t.optString("tm");
          String s = t.optString("s");
          r.sub = tm + (s.isEmpty() ? "" : (tm.isEmpty() ? "" : " · ") + s);
          r.color = t.optInt("rot", 0) == 1 ? ROT : RED;
          r.sort = tm.length() >= 5 ? 2 + Integer.parseInt(tm.substring(0, 2)) * 60 + Integer.parseInt(tm.substring(3, 5)) : 1;
          if (live) {
            boolean old = due.compareTo(today) < 0;
            if (!old && due.equals(today) && tm.length() >= 5) {
              int tmin = Integer.parseInt(tm.substring(0, 2)) * 60 + Integer.parseInt(tm.substring(3, 5));
              int nmin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE);
              if (tmin + 120 < nmin) { old = true; r.sub = "Atrasada " + tm + (s.isEmpty() ? "" : " · " + s); }
            }
            if (old) r.sort = 1;
          }
          days.get(idx).add(r);
        } catch (Exception e) {}
      }
    } catch (Exception e) {}

    if (hasPerm(c)) {
      Map<Long, Boolean> calOn = new HashMap<>();
      // Os calendários "Holidays in Israel" do Google (xx.jewish#holiday) trazem também datas cristãs e muçulmanas.
      // Quem já tem o "Feriados judaicos" (xx.judaism#holiday) no celular não precisa deles: ficam de fora.
      List<Long> israel = new ArrayList<>();
      boolean judaism = false;
      Cursor cc = null;
      try {
        cc = c.getContentResolver().query(CalendarContract.Calendars.CONTENT_URI,
            new String[]{CalendarContract.Calendars._ID, CalendarContract.Calendars.VISIBLE, CalendarContract.Calendars.SYNC_EVENTS, CalendarContract.Calendars.OWNER_ACCOUNT}, null, null, null);
        while (cc != null && cc.moveToNext()) {
          boolean on = cc.getInt(1) == 1 || cc.getInt(2) == 1;
          calOn.put(cc.getLong(0), on);
          String owner = cc.getString(3) == null ? "" : cc.getString(3);
          if (owner.contains(".jewish#holiday@")) israel.add(cc.getLong(0));
          if (on && owner.contains(".judaism#holiday@")) judaism = true;
        }
        if (judaism) for (Long id : israel) calOn.put(id, false);
      } catch (Exception e) {} finally { if (cc != null) cc.close(); }

      Cursor cur = null;
      try {
        Uri.Builder b = CalendarContract.Instances.CONTENT_URI.buildUpon();
        ContentUris.appendId(b, t0 - 86400000L);
        ContentUris.appendId(b, t1 + 86400000L);
        String[] proj = {CalendarContract.Instances.EVENT_ID, CalendarContract.Instances.TITLE, CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END, CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.CALENDAR_COLOR,
            CalendarContract.Instances.SELF_ATTENDEE_STATUS, CalendarContract.Instances.STATUS, CalendarContract.Instances.CALENDAR_ID, CalendarContract.Instances.CALENDAR_DISPLAY_NAME};
        cur = c.getContentResolver().query(b.build(), proj, null, null, CalendarContract.Instances.BEGIN + " ASC");
        SimpleDateFormat utc = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
        utc.setTimeZone(TimeZone.getTimeZone("UTC"));
        SimpleDateFormat loc = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
        while (cur != null && cur.moveToNext()) {
          try {
            Boolean on0 = calOn.get(cur.getLong(8));
            if (on0 != null && !on0) continue;
            if (cur.getInt(6) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue;
            if (cur.getInt(7) == CalendarContract.Events.STATUS_CANCELED) continue;
            long be = cur.getLong(2), en = cur.getLong(3);
            boolean all = cur.getInt(4) == 1;
            String title = cur.getString(1);
            int col = cur.getInt(5) | 0xFF000000;
            String cn = cur.getString(9);
            if (cn != null && cn.toLowerCase(Locale.ROOT).contains("worthy")) col = 0xFF039BE5;
            String sdU = utc.format(new java.util.Date(be)), edU = utc.format(new java.util.Date(Math.max(be, en - 1)));
            for (int i = 0; i < n; i++) {
              String d = keys.get(i);
              boolean on;
              if (all) on = d.compareTo(sdU) >= 0 && d.compareTo(edU) <= 0;
              else {
                Calendar ds = (Calendar) k.clone(); ds.add(Calendar.DAY_OF_MONTH, i);
                long s0 = ds.getTimeInMillis(); ds.add(Calendar.DAY_OF_MONTH, 1); long s1 = ds.getTimeInMillis();
                on = (be < s1 && en > s0) || (be == en && be >= s0 && be < s1);
              }
              if (!on) continue;
              if (live && i == todayIdx && !all && en < now.getTimeInMillis() - 7200000L) continue;
              Row r = new Row();
              r.kind = EVENT; r.evId = cur.getLong(0); r.begin = be; r.end = en; r.color = col;
              r.title = title == null || title.isEmpty() ? "(sem título)" : title;
              if (all) { r.sub = ""; r.sort = 0; }
              else {
                boolean st = loc.format(new java.util.Date(be)).equals(d);
                boolean et = loc.format(new java.util.Date(en)).equals(d);
                r.sub = st ? hm(be) + " – " + hm(en) : (et ? "até " + hm(en) : "o dia todo");
                Calendar bc = Calendar.getInstance(); bc.setTimeInMillis(be);
                r.sort = st ? 2 + bc.get(Calendar.HOUR_OF_DAY) * 60 + bc.get(Calendar.MINUTE) : 1;
              }
              days.get(i).add(r);
            }
          } catch (Exception e) {}
        }
      } catch (Exception e) {
      } finally { if (cur != null) cur.close(); }
    }
    for (List<Row> L : days)
      Collections.sort(L, (p, q) -> p.sort != q.sort ? Integer.compare(p.sort, q.sort) : Integer.compare(p.kind == EVENT ? 0 : 1, q.kind == EVENT ? 0 : 1));
    return days;
  }

  static RemoteViews render(Context c, Row r, int p, boolean dateCol) {
      RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget_item);
      v.setViewVisibility(R.id.wdcol, dateCol ? View.VISIBLE : View.GONE);
      String[] d = r.day.split("\\|", -1);
      if (r.first) {
        v.setTextViewText(R.id.wdow, d.length > 0 ? d[0] : "");
        v.setTextViewText(R.id.wdnum, d.length > 1 ? d[1] : "");
        v.setInt(R.id.wdnum, "setBackgroundResource", r.today ? R.drawable.widget_today : 0);
        v.setTextColor(R.id.wdnum, r.today ? Color.WHITE : tc(c, R.color.w_text));
        v.setTextColor(R.id.wdow, r.today ? tc(c, R.color.w_accent) : tc(c, R.color.w_sub));
        v.setViewPadding(R.id.wroot, 0, p == 0 ? 0 : (int) (10 * c.getResources().getDisplayMetrics().density), 0, 0);
      } else {
        v.setTextViewText(R.id.wdow, "");
        v.setTextViewText(R.id.wdnum, "");
        v.setInt(R.id.wdnum, "setBackgroundResource", 0);
        v.setViewPadding(R.id.wroot, 0, 0, 0, 0);
      }
      boolean light = r.kind != EMPTY && isLight(r.color);
      v.setInt(R.id.wpbg, "setColorFilter", r.kind == EMPTY ? r.color : strong(r.color));
      v.setTextViewText(R.id.wt, r.title);
      v.setTextColor(R.id.wt, r.kind == EMPTY ? tc(c, R.color.w_sub) : light ? Color.parseColor("#1f1f1f") : Color.WHITE);
      v.setTextColor(R.id.wdone, light ? Color.parseColor("#1f1f1f") : Color.WHITE);
      v.setTextViewText(R.id.ws, r.sub);
      v.setTextColor(R.id.ws, r.kind == EMPTY ? tc(c, R.color.w_sub) : light ? Color.parseColor("#3c3c3c") : Color.parseColor("#e6ffffff"));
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


  static class Factory implements RemoteViewsService.RemoteViewsFactory {
    private final Context c;
    private List<Row> rows = new ArrayList<>();

    Factory(Context c) { this.c = c; }

    @Override public void onCreate() {}
    @Override public void onDestroy() {}

    @Override
    public void onDataSetChanged() {
      List<Row> out = new ArrayList<>();
      Calendar k = Calendar.getInstance();
      k.set(Calendar.HOUR_OF_DAY, 0); k.set(Calendar.MINUTE, 0); k.set(Calendar.SECOND, 0); k.set(Calendar.MILLISECOND, 0);
      List<List<Row>> days = collect(c, k, DAYS, true);
      SimpleDateFormat dow = new SimpleDateFormat("EEE", new Locale("pt", "BR"));
      for (int i = 0; i < DAYS; i++) {
        List<Row> L = days.get(i);
        if (L.isEmpty() && i == 0) {
          Row r = new Row(); r.kind = EMPTY; r.title = "Nada para hoje 🎉"; r.color = tc(c, R.color.w_empty); L.add(r);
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
      if (!hasPerm(c)) {
        Row r = new Row(); r.kind = PERM; r.first = true; r.day = "|"; r.title = "Toque para mostrar a agenda"; r.sub = "Abra o app e permita ler o calendário"; r.color = Color.parseColor("#80868b");
        out.add(0, r);
      }
      rows = out;
    }

    @Override public int getCount() { return rows.size(); }

    @Override
    public RemoteViews getViewAt(int p) {
      if (p >= rows.size()) return new RemoteViews(c.getPackageName(), R.layout.widget_item);
      return render(c, rows.get(p), p, true);
    }

    @Override public RemoteViews getLoadingView() { return null; }
    @Override public int getViewTypeCount() { return 1; }
    @Override public long getItemId(int p) { return p; }
    @Override public boolean hasStableIds() { return false; }
  }
}
EOF

cat > $J/DayService.java <<'EOF'
package com.tarefas.casa;

import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;

public class DayService extends RemoteViewsService {
  @Override
  public RemoteViewsFactory onGetViewFactory(Intent intent) {
    return new F(getApplicationContext(), intent.getIntExtra("wid", 0));
  }

  static class F implements RemoteViewsService.RemoteViewsFactory {
    final Context c; final int wid;
    List<WidgetService.Row> rows = new ArrayList<>();
    F(Context c, int wid) { this.c = c; this.wid = wid; }
    @Override public void onCreate() {}
    @Override public void onDestroy() {}
    @Override
    public void onDataSetChanged() {
      rows = new ArrayList<>();
      String d = c.getSharedPreferences("tarefas_widget", 0).getString("mday" + wid, "");
      if (d.isEmpty()) return;
      try {
        Calendar k = Calendar.getInstance();
        k.setTime(new SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(d));
        k.set(Calendar.HOUR_OF_DAY, 0); k.set(Calendar.MINUTE, 0); k.set(Calendar.SECOND, 0); k.set(Calendar.MILLISECOND, 0);
        rows = WidgetService.collect(c, k, 1).get(0);
      } catch (Exception e) {}
      if (rows.isEmpty()) {
        WidgetService.Row r = new WidgetService.Row();
        r.kind = WidgetService.EMPTY; r.title = "Nada neste dia"; r.color = WidgetService.tc(c, R.color.w_empty);
        rows.add(r);
      }
    }
    @Override public int getCount() { return rows.size(); }
    @Override public RemoteViews getViewAt(int p) {
      if (p >= rows.size()) return new RemoteViews(c.getPackageName(), R.layout.widget_item);
      return WidgetService.render(c, rows.get(p), p, false);
    }
    @Override public RemoteViews getLoadingView() { return null; }
    @Override public int getViewTypeCount() { return 1; }
    @Override public long getItemId(int p) { return p; }
    @Override public boolean hasStableIds() { return false; }
  }
}
EOF

cat > $J/MonthWidget.java <<'EOF'
package com.tarefas.casa;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.net.Uri;
import android.view.View;
import android.widget.RemoteViews;
import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;

public class MonthWidget extends AppWidgetProvider {
  static final String NAV = "com.tarefas.casa.MONTH_NAV";
  static final String DAY = "com.tarefas.casa.MONTH_DAY";
  static final int CHIPS = 8;

  @Override
  public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
    for (int id : ids) upd(c, m, id);
  }

  @Override
  public void onReceive(Context c, Intent i) {
    super.onReceive(c, i);
    if (NAV.equals(i.getAction())) {
      int id = i.getIntExtra("wid", 0), d = i.getIntExtra("d", 0);
      SharedPreferences sp = c.getSharedPreferences("tarefas_widget", 0);
      int off = d == 0 ? 0 : sp.getInt("moff" + id, 0) + d;
      sp.edit().putInt("moff" + id, off).apply();
      sp.edit().putString("mday" + id, "").apply();
      upd(c, AppWidgetManager.getInstance(c), id);
    } else if (DAY.equals(i.getAction())) {
      int id = i.getIntExtra("wid", 0);
      c.getSharedPreferences("tarefas_widget", 0).edit().putString("mday" + id, i.getStringExtra("day")).apply();
      upd(c, AppWidgetManager.getInstance(c), id);
    }
  }

  @Override
  public void onAppWidgetOptionsChanged(Context c, AppWidgetManager m, int id, android.os.Bundle o) {
    upd(c, m, id);
  }

  // Tocar no dia abre o app na visão do dia (grade de horas)
  static PendingIntent dayPi(Context c, int id, int i, String day) {
    Intent x = new Intent(c, MainActivity.class);
    x.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    x.putExtra("day", day);
    return PendingIntent.getActivity(c, id * 100 + i + 2000, x, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
  }

  static void refreshAll(Context c) {
    AppWidgetManager m = AppWidgetManager.getInstance(c);
    for (int id : m.getAppWidgetIds(new ComponentName(c, MonthWidget.class))) upd(c, m, id);
  }

  static int rid(Context c, String n) { return c.getResources().getIdentifier(n, "id", c.getPackageName()); }

  static PendingIntent nav(Context c, int id, int d) {
    Intent i = new Intent(c, MonthWidget.class);
    i.setAction(NAV);
    i.putExtra("wid", id);
    i.putExtra("d", d);
    return PendingIntent.getBroadcast(c, id * 10 + d + 5, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
  }

  static void upd(Context c, AppWidgetManager m, int id) {
    RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.widget_month);
    int off = c.getSharedPreferences("tarefas_widget", 0).getInt("moff" + id, 0);
    Locale br = new Locale("pt", "BR");
    Calendar first = Calendar.getInstance();
    first.set(Calendar.DAY_OF_MONTH, 1);
    first.set(Calendar.HOUR_OF_DAY, 0); first.set(Calendar.MINUTE, 0); first.set(Calendar.SECOND, 0); first.set(Calendar.MILLISECOND, 0);
    first.add(Calendar.MONTH, off);
    int month = first.get(Calendar.MONTH);
    String title = new SimpleDateFormat("MMMM 'de' yyyy", br).format(first.getTime());
    v.setTextViewText(R.id.mtitle, title.substring(0, 1).toUpperCase() + title.substring(1));

    Calendar start = (Calendar) first.clone();
    start.add(Calendar.DAY_OF_MONTH, -(first.get(Calendar.DAY_OF_WEEK) - Calendar.SUNDAY));
    List<List<WidgetService.Row>> days = WidgetService.collect(c, start, 42);
    String today = WidgetService.ymd(Calendar.getInstance());

    // quantos itens cabem em cada dia, conforme o tamanho do widget
    android.os.Bundle op = m.getAppWidgetOptions(id);
    boolean land = c.getResources().getConfiguration().orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE;
    int hdp = op.getInt(land ? AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT : AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 320);
    Calendar w6c = (Calendar) start.clone(); w6c.add(Calendar.DAY_OF_MONTH, 35);
    int weeks = w6c.get(Calendar.MONTH) == month ? 6 : 5;
    int fit = (int) (((hdp - 72) / (float) weeks - 24) / 12.5f);
    int chips = Math.max(2, Math.min(CHIPS, fit));

    for (int i = 0; i < 42; i++) {
      Calendar d = (Calendar) start.clone();
      d.add(Calendar.DAY_OF_MONTH, i);
      boolean inMonth = d.get(Calendar.MONTH) == month;
      boolean isToday = WidgetService.ymd(d).equals(today);
      int dn = rid(c, "md" + i);
      v.setTextViewText(dn, String.valueOf(d.get(Calendar.DAY_OF_MONTH)));
      v.setInt(dn, "setBackgroundResource", isToday ? R.drawable.widget_today : 0);
      v.setTextColor(dn, isToday ? Color.WHITE : inMonth ? WidgetService.tc(c, R.color.w_text) : WidgetService.tc(c, R.color.w_muted));
      List<WidgetService.Row> L = days.get(i);
      int shown = L.size() <= chips ? L.size() : chips - 1;
      for (int j = 0; j < CHIPS; j++) {
        int ch = rid(c, "me" + i + "_" + j);
        if (j < shown) {
          WidgetService.Row r = L.get(j);
          v.setViewVisibility(ch, View.VISIBLE);
          v.setTextViewText(ch, r.title);
          v.setInt(ch, "setBackgroundColor", WidgetService.strong(r.color));
          v.setTextColor(ch, WidgetService.isLight(r.color) ? Color.parseColor("#1f1f1f") : Color.WHITE);
        } else {
          v.setViewVisibility(ch, View.GONE);
        }
      }
      int more = rid(c, "mm" + i);
      if (L.size() > shown) { v.setViewVisibility(more, View.VISIBLE); v.setTextViewText(more, "+" + (L.size() - shown)); }
      else v.setViewVisibility(more, View.GONE);
      v.setOnClickPendingIntent(rid(c, "mc" + i), dayPi(c, id, i, WidgetService.ymd(d)));
    }
    // 6ª semana só se o mês precisar
    Calendar w6 = (Calendar) start.clone(); w6.add(Calendar.DAY_OF_MONTH, 35);
    v.setViewVisibility(R.id.mrow5, w6.get(Calendar.MONTH) == month ? View.VISIBLE : View.GONE);

    v.setOnClickPendingIntent(R.id.mprev, nav(c, id, -1));
    v.setOnClickPendingIntent(R.id.mnext, nav(c, id, 1));
    v.setOnClickPendingIntent(R.id.mtitle, nav(c, id, 0));
    Intent quick = new Intent(c, MainActivity.class);
    quick.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    quick.putExtra("quick", "1");
    v.setOnClickPendingIntent(R.id.mref, TarefasWidget.refreshPi(c));
    v.setOnClickPendingIntent(R.id.madd, PendingIntent.getActivity(c, 3, quick, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
    // Modo dia: lista do dia escolhido (eventos + tarefas) no próprio widget
    String sel = c.getSharedPreferences("tarefas_widget", 0).getString("mday" + id, "");
    boolean dayMode = !sel.isEmpty();
    v.setViewVisibility(R.id.mgrid, dayMode ? View.GONE : View.VISIBLE);
    v.setViewVisibility(R.id.mdaybox, dayMode ? View.VISIBLE : View.GONE);
    v.setViewVisibility(R.id.mprev, dayMode ? View.GONE : View.VISIBLE);
    v.setViewVisibility(R.id.mnext, dayMode ? View.GONE : View.VISIBLE);
    v.setViewVisibility(R.id.mback, dayMode ? View.VISIBLE : View.GONE);
    v.setOnClickPendingIntent(R.id.mback, nav(c, id, 0));
    if (dayMode) {
      try {
        java.util.Date dd = new SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(sel);
        String t = new SimpleDateFormat("EEEE, d 'de' MMMM", br).format(dd);
        v.setTextViewText(R.id.mtitle, t.substring(0, 1).toUpperCase() + t.substring(1));
      } catch (Exception e) {}
      Intent svc = new Intent(c, DayService.class);
      svc.putExtra("wid", id);
      svc.setData(Uri.parse("tarefas://day/" + id));
      v.setRemoteAdapter(R.id.mdlist, svc);
      v.setPendingIntentTemplate(R.id.mdlist, PendingIntent.getActivity(c, 4000 + id, new Intent(c, WidgetClickActivity.class), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE));
    }
    m.updateAppWidget(id, v);
    if (dayMode) m.notifyAppWidgetViewDataChanged(id, R.id.mdlist);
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
            android:textColor="@color/w_text"
            android:textSize="17sp"
            android:fontFamily="sans-serif-medium" />
        <TextView
            android:id="@+id/wref"
            android:layout_width="36dp"
            android:layout_height="36dp"
            android:layout_marginEnd="4dp"
            android:gravity="center"
            android:text="↻"
            android:textColor="@color/w_icon"
            android:textSize="22sp" />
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
        android:textColor="@color/w_sub"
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
        android:id="@+id/wdcol"
        android:layout_width="44dp"
        android:layout_height="wrap_content"
        android:orientation="vertical"
        android:gravity="center_horizontal">
        <TextView
            android:id="@+id/wdow"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:textColor="@color/w_sub"
            android:textSize="11sp" />
        <TextView
            android:id="@+id/wdnum"
            android:layout_width="30dp"
            android:layout_height="30dp"
            android:gravity="center"
            android:textColor="@color/w_text"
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
    <solid android:color="@color/w_bg" />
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

cat > $R/layout/widget_month.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android" android:layout_width="match_parent" android:layout_height="match_parent" android:orientation="vertical" android:background="@drawable/widget_bg" android:paddingStart="8dp" android:paddingEnd="8dp" android:paddingTop="10dp" android:paddingBottom="8dp">
<LinearLayout android:layout_width="match_parent" android:layout_height="wrap_content" android:orientation="horizontal" android:gravity="center_vertical" android:paddingStart="6dp" android:paddingBottom="4dp">
<TextView android:id="@+id/mback" android:layout_width="34dp" android:layout_height="34dp" android:gravity="center" android:text="←" android:textColor="@color/w_icon" android:textSize="20sp" android:visibility="gone" />
<TextView android:id="@+id/mtitle" android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:textColor="@color/w_text" android:textSize="17sp" android:fontFamily="sans-serif-medium" />
<TextView android:id="@+id/mprev" android:layout_width="36dp" android:layout_height="36dp" android:gravity="center" android:text="‹" android:textColor="@color/w_icon" android:textSize="24sp" />
<TextView android:id="@+id/mnext" android:layout_width="36dp" android:layout_height="36dp" android:gravity="center" android:text="›" android:textColor="@color/w_icon" android:textSize="24sp" />
<TextView android:id="@+id/mref" android:layout_width="34dp" android:layout_height="34dp" android:layout_marginStart="2dp" android:gravity="center" android:text="↻" android:textColor="@color/w_icon" android:textSize="20sp" />
<TextView android:id="@+id/madd" android:layout_width="34dp" android:layout_height="34dp" android:layout_marginStart="4dp" android:gravity="center" android:text="+" android:textColor="#ffffff" android:textSize="20sp" android:background="@drawable/widget_add" />
</LinearLayout>
<LinearLayout android:id="@+id/mdaybox" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="vertical" android:visibility="gone">
<ListView android:id="@+id/mdlist" android:layout_width="match_parent" android:layout_height="match_parent" android:divider="@null" android:dividerHeight="0dp" android:scrollbars="none" />
</LinearLayout>
<LinearLayout android:id="@+id/mgrid" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="vertical">
<LinearLayout android:layout_width="match_parent" android:layout_height="wrap_content" android:orientation="horizontal" android:paddingBottom="2dp">
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="D" android:textColor="@color/w_sub" android:textSize="11sp" />
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="S" android:textColor="@color/w_sub" android:textSize="11sp" />
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="T" android:textColor="@color/w_sub" android:textSize="11sp" />
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="Q" android:textColor="@color/w_sub" android:textSize="11sp" />
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="Q" android:textColor="@color/w_sub" android:textSize="11sp" />
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="S" android:textColor="@color/w_sub" android:textSize="11sp" />
<TextView android:layout_width="0dp" android:layout_height="wrap_content" android:layout_weight="1" android:gravity="center" android:text="S" android:textColor="@color/w_sub" android:textSize="11sp" />
</LinearLayout>
<LinearLayout android:id="@+id/mrow0" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="horizontal">
<LinearLayout android:id="@+id/mc0" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md0" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me0_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me0_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm0" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc1" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md1" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me1_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me1_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm1" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc2" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md2" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me2_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me2_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm2" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc3" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md3" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me3_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me3_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm3" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc4" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md4" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me4_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me4_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm4" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc5" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md5" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me5_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me5_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm5" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc6" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md6" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me6_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me6_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm6" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
</LinearLayout>
<LinearLayout android:id="@+id/mrow1" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="horizontal">
<LinearLayout android:id="@+id/mc7" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md7" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me7_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me7_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm7" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc8" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md8" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me8_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me8_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm8" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc9" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md9" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me9_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me9_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm9" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc10" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md10" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me10_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me10_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm10" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc11" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md11" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me11_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me11_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm11" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc12" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md12" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me12_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me12_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm12" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc13" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md13" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me13_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me13_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm13" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
</LinearLayout>
<LinearLayout android:id="@+id/mrow2" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="horizontal">
<LinearLayout android:id="@+id/mc14" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md14" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me14_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me14_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm14" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc15" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md15" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me15_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me15_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm15" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc16" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md16" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me16_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me16_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm16" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc17" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md17" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me17_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me17_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm17" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc18" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md18" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me18_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me18_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm18" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc19" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md19" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me19_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me19_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm19" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc20" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md20" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me20_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me20_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm20" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
</LinearLayout>
<LinearLayout android:id="@+id/mrow3" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="horizontal">
<LinearLayout android:id="@+id/mc21" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md21" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me21_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me21_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm21" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc22" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md22" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me22_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me22_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm22" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc23" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md23" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me23_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me23_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm23" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc24" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md24" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me24_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me24_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm24" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc25" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md25" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me25_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me25_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm25" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc26" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md26" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me26_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me26_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm26" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc27" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md27" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me27_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me27_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm27" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
</LinearLayout>
<LinearLayout android:id="@+id/mrow4" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="horizontal">
<LinearLayout android:id="@+id/mc28" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md28" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me28_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me28_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm28" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc29" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md29" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me29_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me29_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm29" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc30" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md30" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me30_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me30_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm30" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc31" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md31" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me31_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me31_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm31" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc32" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md32" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me32_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me32_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm32" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc33" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md33" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me33_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me33_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm33" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc34" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md34" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me34_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me34_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm34" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
</LinearLayout>
<LinearLayout android:id="@+id/mrow5" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" android:orientation="horizontal">
<LinearLayout android:id="@+id/mc35" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md35" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me35_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me35_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm35" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc36" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md36" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me36_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me36_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm36" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc37" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md37" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me37_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me37_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm37" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc38" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md38" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me38_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me38_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm38" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc39" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md39" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me39_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me39_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm39" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc40" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md40" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me40_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me40_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm40" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
<LinearLayout android:id="@+id/mc41" android:layout_width="0dp" android:layout_height="match_parent" android:layout_weight="1" android:orientation="vertical" android:gravity="center_horizontal" android:paddingStart="1dp" android:paddingEnd="1dp">
<TextView android:id="@+id/md41" android:layout_width="22dp" android:layout_height="22dp" android:gravity="center" android:textSize="11.5sp" android:textColor="@color/w_text" />
<TextView android:id="@+id/me41_0" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_1" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_2" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_3" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_4" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_5" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_6" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/me41_7" android:layout_width="match_parent" android:layout_height="wrap_content" android:layout_marginTop="1dp" android:paddingStart="2dp" android:paddingEnd="1dp" android:textSize="9sp" android:maxLines="1" android:ellipsize="none" android:visibility="invisible" />
<TextView android:id="@+id/mm41" android:layout_width="match_parent" android:layout_height="wrap_content" android:gravity="center" android:textSize="9sp" android:textColor="@color/w_sub" android:visibility="gone" />
</LinearLayout>
</LinearLayout>
</LinearLayout>
</LinearLayout>
EOF

cat > $R/xml/widget_month_info.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="250dp"
    android:minHeight="250dp"
    android:minResizeWidth="180dp"
    android:minResizeHeight="180dp"
    android:resizeMode="horizontal|vertical"
    android:updatePeriodMillis="1800000"
    android:initialLayout="@layout/widget_month"
    android:widgetCategory="home_screen"
    android:description="@string/widget_month_desc" />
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

cat > $R/values/widget_colors.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="w_bg">#FFFFFF</color>
    <color name="w_text">#1F1F1F</color>
    <color name="w_sub">#5F6368</color>
    <color name="w_icon">#444746</color>
    <color name="w_muted">#9AA0A6</color>
    <color name="w_empty">#E8EAED</color>
    <color name="w_accent">#0B57D0</color>
    <color name="w_onaccent">#FFFFFF</color>
</resources>
EOF

cat > $R/values-night/widget_colors.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="w_bg">#202124</color>
    <color name="w_text">#E8EAED</color>
    <color name="w_sub">#9AA0A6</color>
    <color name="w_icon">#C4C7C5</color>
    <color name="w_muted">#6F7378</color>
    <color name="w_empty">#3C4043</color>
    <color name="w_accent">#8AB4F8</color>
    <color name="w_onaccent">#202124</color>
</resources>
EOF

cat > $R/values/widget_strings.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="widget_desc">Agenda e tarefas dos próximos 14 dias</string>
    <string name="widget_agora_desc">A tarefa ou o evento da vez e o que vem depois</string>
    <string name="widget_month_desc">Mês com eventos e tarefas</string>
    <string name="sc_add">Anotar</string>
    <string name="sc_add_long">Anotar nova tarefa</string>
    <string name="tile_label">Anotar</string>
</resources>
EOF

M=android/app/src/main/AndroidManifest.xml
# ler a agenda do celular (todos os calendários sincronizados)
sed -i 's#<application#<uses-permission android:name="android.permission.READ_CALENDAR"/><application#' $M
# widget, serviço e atividade de clique
sed -i 's#</application>#<receiver android:name=".TarefasWidget" android:exported="true" android:label="Tarefas · Agenda"><intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter><meta-data android:name="android.appwidget.provider" android:resource="@xml/widget_info"/></receiver><service android:name=".WidgetService" android:permission="android.permission.BIND_REMOTEVIEWS" android:exported="false"/><service android:name=".DayService" android:permission="android.permission.BIND_REMOTEVIEWS" android:exported="false"/><receiver android:name=".MonthWidget" android:exported="true" android:label="Tarefas · Mês"><intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter><meta-data android:name="android.appwidget.provider" android:resource="@xml/widget_month_info"/></receiver><service android:name=".QuickTileService" android:exported="true" android:label="@string/tile_label" android:icon="@drawable/ic_tile" android:permission="android.permission.BIND_QUICK_SETTINGS_TILE"><intent-filter><action android:name="android.service.quicksettings.action.QS_TILE"/></intent-filter></service><activity android:name=".WidgetClickActivity" android:theme="@android:style/Theme.NoDisplay" android:excludeFromRecents="true" android:exported="false"/><receiver android:name=".AgoraWidget" android:exported="true" android:label="Tarefas · Agora"><intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter><meta-data android:name="android.appwidget.provider" android:resource="@xml/widget_agora_info"/></receiver><service android:name=".AgoraWidget$Service" android:permission="android.permission.BIND_REMOTEVIEWS" android:exported="false"/><receiver android:name=".AgoraNotif" android:exported="false"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED"/><action android:name="android.intent.action.MY_PACKAGE_REPLACED"/></intent-filter></receiver></application>#' $M
# atalho do ícone (pressionar e segurar o ícone do app)
perl -0pi -e 's#</intent-filter>#</intent-filter><meta-data android:name="android.app.shortcuts" android:resource="\@xml/shortcuts"/>#' $M
grep -q "TarefasWidget" $M
grep -q "android.app.shortcuts" $M
grep -q "READ_CALENDAR" $M
grep -q "MonthWidget" $M
grep -q "QuickTileService" $M
grep -q "AgoraNotif" $M
grep -q "AgoraWidget" $M
echo "Widget, atalho e botão Feito criados"
