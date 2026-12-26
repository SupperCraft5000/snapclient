#pragma once

#include "esp_http_server.h"

#define UI_LIVE_URI_HANDLERS 1

/* start counting dropouts and recording the Wi-Fi signal */
void ui_live_init(void);
void ui_live_register_handlers(httpd_handle_t server);
