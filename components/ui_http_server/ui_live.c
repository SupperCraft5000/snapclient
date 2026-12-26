/*
 * Live values for the app UI (CONFIG_SNAPCLIENT_APP_UI): GET /api/live.
 *
 * Counts dropouts and keeps the Wi-Fi signal of the last hour, one value per
 * minute, in 120 B of static RAM. The response is written from the stack, no
 * heap: the page polls it.
 */

#include "ui_live.h"

#include <inttypes.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#include "esp_app_desc.h"
#include "esp_heap_caps.h"
#include "esp_log.h"
#include "esp_netif.h"
#include "esp_system.h"
#include "esp_timer.h"
#include "esp_wifi.h"
#include "network_interface.h"
#include "player.h"
#include "settings_manager.h"
#include "wifi_interface.h"

static const char *TAG = "UI_LIVE";

// main
extern struct netconn *lwipNetconn;
extern const char *connection_get_last_snapserver_host(void);
extern uint16_t connection_get_last_snapserver_port(void);
extern uint32_t connection_get_last_snapserver_connect_uptime_sec(void);
extern void sc_get_volume(int *volume, bool *muted);
extern int sc_get_server_buffer_ms(void);

/* ---------- dropouts ---------- */

/* A dropout: playback stopped (RESYNC_HARD2) and came back (RESYNC_INITIAL),
 * and it was not just a pause of the stream, which looks the same to the player.
 * It counts if the gap was short, if audio arrived too late in between, or if the
 * connection to the server was lost. Restarts within DROPOUT_MERGE_US are one
 * dropout: while catching up they come many times per second. */
#define GAP_SHORT_US 1000000LL
#define GAP_LATE_US 10000000LL
#define GAP_RECONNECT_US 60000000LL
#define DROPOUT_MERGE_US 2000000LL

static volatile uint32_t dropouts = 0;

/* runs in the player task (and the decoder's for events ignored here) */
static void on_player_event(player_event_t event, int64_t value) {
  static int64_t lost_at = 0;  // playback stopped, not back yet
  static int64_t counted_at = 0;
  static bool late = false;  // audio came too late since then

  if (event == PLAYER_EVENT_RESYNC_HARD2) {
    if (lost_at == 0) {
      lost_at = esp_timer_get_time();
      late = false;
    }
  } else if (event == PLAYER_EVENT_RESYNC_HARD1 ||
             event == PLAYER_EVENT_LATE_SKIP) {
    late = true;
  } else if (event == PLAYER_EVENT_RESYNC_INITIAL && lost_at != 0) {
    int64_t now = esp_timer_get_time();
    int64_t gap = now - lost_at;
    // seconds: a reconnect in the second of the loss counts too
    bool reconnected = connection_get_last_snapserver_connect_uptime_sec() >=
                       (uint32_t)(lost_at / 1000000);
    if (gap < GAP_SHORT_US || (late && gap < GAP_LATE_US) ||
        (reconnected && gap < GAP_RECONNECT_US)) {
      if (counted_at == 0 || lost_at - counted_at > DROPOUT_MERGE_US) {
        dropouts++;
      }
      counted_at = now;
    }
    lost_at = 0;
  }
}

/* ---------- interfaces ---------- */

// Wi-Fi, then Ethernet: "eth", with several of them "eth0" and so on. The
// default interface of esp_netif is no help, it may be one that is down.
static esp_netif_t *netifs[5];
#define NETIFS (sizeof(netifs) / sizeof(netifs[0]))

/* the first Ethernet interface that is up, or NULL */
static esp_netif_t *eth_up(void) {
  for (size_t i = 1; i < NETIFS; i++) {
    if (netifs[i] != NULL && network_is_netif_up(netifs[i])) {
      return netifs[i];
    }
  }
  return NULL;
}

static void netifs_init(void) {
  static const char *const desc[NETIFS] = {
      NETWORK_INTERFACE_DESC_STA, NETWORK_INTERFACE_DESC_ETH,
      NETWORK_INTERFACE_DESC_ETH "0", NETWORK_INTERFACE_DESC_ETH "1",
      NETWORK_INTERFACE_DESC_ETH "2"};
  for (size_t i = 0; i < NETIFS; i++) {
    netifs[i] = network_get_netif_from_desc(desc[i]);
  }
}

/* ---------- history ---------- */

#define HISTORY 60  // minutes

static struct {
  int8_t rssi;  // dBm, 0: not on Wi-Fi
  uint8_t dropouts;
} history[HISTORY];
static uint8_t history_next = 0;   // oldest entry once full
static uint8_t history_count = 0;

/* esp_timer task, 2 KB stack: no logging here */
static void sample(void *arg) {
  static uint32_t seen = 0;
  uint32_t total = dropouts;
  uint32_t n = total - seen;
  int rssi = 0;

  seen = total;
  if (esp_wifi_sta_get_rssi(&rssi) != ESP_OK) {
    rssi = 0;
  }
  history[history_next].rssi = (int8_t)rssi;
  history[history_next].dropouts = n > 255 ? 255 : n;
  history_next = (history_next + 1) % HISTORY;
  if (history_count < HISTORY) {
    history_count++;
  }
}

void ui_live_init(void) {
  static bool started = false;
  if (started) {
    return;
  }
  started = true;
  netifs_init();
#if !CONFIG_SNAPCLIENT_SYNC_DIAG
  player_set_event_cb(on_player_event);
#else
  (void)on_player_event;  // the diagnostics use the only callback
#endif

  const esp_timer_create_args_t args = {
      .callback = sample,
      .name = "ui_live",
      .skip_unhandled_events = true,
  };
  esp_timer_handle_t timer;
  esp_err_t err = esp_timer_create(&args, &timer);
  if (err == ESP_OK) {
    err = esp_timer_start_periodic(timer, 60 * 1000000ULL);
  }
  if (err != ESP_OK) {
    ESP_LOGE(TAG, "no history: %s", esp_err_to_name(err));
  }
}

/* ---------- response ---------- */

typedef struct {
  httpd_req_t *req;
  esp_err_t err;
  size_t len;
  char buf[256];
} writer_t;

static void flush(writer_t *w) {
  if (w->err == ESP_OK && w->len > 0) {
    w->err = httpd_resp_send_chunk(w->req, w->buf, w->len);
  }
  w->len = 0;
}

/* appends one piece, which must fit in the buffer on its own */
static void __attribute__((format(printf, 2, 3))) put(writer_t *w,
                                                      const char *fmt, ...) {
  for (int tries = 0; tries < 2; tries++) {
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(w->buf + w->len, sizeof(w->buf) - w->len, fmt, ap);
    va_end(ap);
    if (n < 0) {
      return;
    }
    if ((size_t)n < sizeof(w->buf) - w->len) {
      w->len += n;
      return;
    }
    flush(w);
  }
}

/* ,"key":"escaped value" */
static void put_str(writer_t *w, const char *key, const char *s) {
  put(w, ",\"%s\":\"", key);
  for (; *s; s++) {
    unsigned char c = (unsigned char)*s;
    if (c < 0x20 || c == '"' || c == '\\') {
      put(w, "\\u%04x", c);
    } else {
      put(w, "%c", c);
    }
  }
  put(w, "\"");
}

static const char *b(bool v) { return v ? "true" : "false"; }

static esp_err_t live_handler(httpd_req_t *req) {
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");

  writer_t w = {.req = req, .err = ESP_OK, .len = 0};
  int volume;
  bool muted, power_save = false, playing;
  uint32_t waiting, slots, chunk_us, dma_us;
  sc_get_volume(&volume, &muted);
  settings_get_power_save(&power_save);
  player_get_buffer_fill(&waiting, &slots, &chunk_us, &dma_us);
  playing = wifi_playback_active();

  put(&w, "{\"up\":%" PRIu32 ",\"connected\":%s,\"playing\":%s",
      (uint32_t)(esp_timer_get_time() / 1000000), b(lwipNetconn != NULL), b(playing));
  put(&w, ",\"volume\":%d,\"muted\":%s,\"buffer_ms\":%" PRIu32
          ",\"dropouts\":%" PRIu32,
      volume, b(muted),
      playing ? (uint32_t)(((uint64_t)waiting * chunk_us + dma_us) / 1000) : 0,
      dropouts);
  put(&w, ",\"heap\":%u,\"heap_min\":%u,\"psram\":%u,\"power_save\":%s",
      (unsigned)heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT),
      (unsigned)heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL |
                                                MALLOC_CAP_8BIT),
      (unsigned)heap_caps_get_free_size(MALLOC_CAP_SPIRAM), b(power_save));

  put(&w, ",\"buffer_max\":%d", sc_get_server_buffer_ms());

  const char *server = connection_get_last_snapserver_host();
  put_str(&w, "server", server ? server : "");
  put(&w, ",\"server_port\":%u", connection_get_last_snapserver_port());
  put_str(&w, "version", esp_app_get_description()->version);

  esp_netif_ip_info_t ip = {0};
  esp_netif_t *eth = eth_up();
  bool on_eth = eth != NULL;
  if (on_eth || netifs[0] != NULL) {
    esp_netif_get_ip_info(on_eth ? eth : netifs[0], &ip);
  }
  put(&w, ",\"ip\":\"" IPSTR "\",\"ethernet\":%s", IP2STR(&ip.ip), b(on_eth));
  wifi_ap_record_t ap;
  if (wifi_get_ap_record(&ap)) {
    char ssid[sizeof(ap.ssid) + 1] = {0};
    memcpy(ssid, ap.ssid, sizeof(ap.ssid));
    put_str(&w, "ssid", ssid);
    put(&w, ",\"rssi\":%d,\"channel\":%d", ap.rssi, ap.primary);
  }

  put(&w, ",\"reset\":%d", esp_reset_reason());

  // oldest first: [rssi, dropouts] per minute
  put(&w, ",\"history\":[");
  int count = history_count;
  int first = (history_next + HISTORY - count) % HISTORY;
  for (int i = 0; i < count; i++) {
    int k = (first + i) % HISTORY;
    put(&w, "%s[%d,%u]", i ? "," : "", history[k].rssi, history[k].dropouts);
  }
  put(&w, "]}");
  flush(&w);
  httpd_resp_send_chunk(req, NULL, 0);
  return w.err;
}

void ui_live_register_handlers(httpd_handle_t server) {
  static const httpd_uri_t uri = {
      .uri = "/api/live", .method = HTTP_GET, .handler = live_handler};
  httpd_register_uri_handler(server, &uri);
}
