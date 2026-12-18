#ifndef USB_KEY_H
#define USB_KEY_H

#include <linux/miscdevice.h>

int usb_key_start(struct miscdevice *device);
void usb_key_stop(void);
int usb_key_enter(void);
void usb_key_leave(void);

#endif
