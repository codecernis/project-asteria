#pragma once
#include <gtk/gtk.h>
#include <glib-unix.h>
#include <pango/pangocairo.h>
#include <fontconfig/fontconfig.h>

// Swift's main queue, for whoever runs a main loop of their own. CoreFoundation uses the same two.
extern int _dispatch_get_main_queue_handle_4CF(void);
extern void _dispatch_main_queue_callback_4CF(void *message);

// Swift can't call functions that take a list of any length.
static inline GtkAlertDialog *asteria_alert(const char *message) { return gtk_alert_dialog_new("%s", message); }
static inline GtkWidget *asteria_event_widget(void *controller) { return gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(controller)); }

// Properties by name, which also take a list of any length.
static inline void asteria_prefer_dark(gboolean dark) { g_object_set(gtk_settings_get_default(), "gtk-application-prefer-dark-theme", dark, NULL); }
static inline char *asteria_system_font(void) { char *name = NULL; g_object_get(gtk_settings_get_default(), "gtk-font-name", &name, NULL); return name; }
static inline gboolean asteria_save_jpeg(GdkPixbuf *picture, const char *path) { return gdk_pixbuf_save(picture, path, "jpeg", NULL, "quality", "80", NULL); }
