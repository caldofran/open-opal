// Link in place of the SDK. No discovery, connection, telemetry or USB implementation.
#include "Bridge.h"
#include <stdlib.h>

static OpalControls controls;
OpalControls recorded_controls(void) { return controls; }
void opal_set_controls(OpalDeviceHandle *h, OpalControls value) { controls = value; }
void opal_set_boot_logger(OpalLogCallback cb, void *ctx) {}

int opal_list_devices(OpalDeviceInfo *out, int count) { abort(); }
OpalDeviceHandle *opal_open(const char *id, OpalPipelineConfig cfg, OpalFrameCallback cb, void *ctx) { abort(); }
void opal_close(OpalDeviceHandle *h) { abort(); }
const char *opal_last_error(void) { abort(); }
bool opal_get_info(OpalDeviceHandle *h, char *name, size_t n, int *speed, int *w, int *height) { abort(); }
bool opal_get_telemetry(OpalDeviceHandle *h, OpalTelemetry *out) { abort(); }
void opal_trigger_autofocus(OpalDeviceHandle *h) { abort(); }
void opal_set_focus_region(OpalDeviceHandle *h, float x, float y, float w, float height) { abort(); }
void opal_set_exposure_region(OpalDeviceHandle *h, float x, float y, float w, float height) { abort(); }
