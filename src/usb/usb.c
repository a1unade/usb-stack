#include <linux/list.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/rwsem.h>
#include <linux/slab.h>
#include <linux/usb.h>

#include "usb.h"

/* QEMU USB tablet; для физического ключа значения задаются при insmod */
static ushort vid = 0x0627;
static ushort pid = 0x0001;
module_param(vid, ushort, 0444);
module_param(pid, ushort, 0444);
MODULE_PARM_DESC(vid, "USB key vendor ID");
MODULE_PARM_DESC(pid, "USB key product ID");

struct Key {
  struct list_head link;
  struct usb_device *device;
};

static LIST_HEAD(keys);
static DEFINE_MUTEX(events);
static DECLARE_RWSEM(access);
static struct miscdevice *stack_device;
static bool online;
static bool registered;

/* Операции стека входят совместно; извлечение ключа получает write-доступ */
int usb_key_enter(void) {
  if (down_read_interruptible(&access)) return -ERESTARTSYS;
  if (!online) {
    up_read(&access);
    return -ENODEV;
  }
  return 0;
}

void usb_key_leave(void) {
  up_read(&access);
}

static bool matches(struct usb_device *device) {
  return le16_to_cpu(device->descriptor.idVendor) == vid &&
         le16_to_cpu(device->descriptor.idProduct) == pid;
}

/* events удерживается, access не удерживается при вызове misc API */
static int add_key(struct usb_device *device) {
  struct Key *key;
  int result;

  if (!matches(device) || READ_ONCE(device->state) == USB_STATE_NOTATTACHED) return 0;
  list_for_each_entry(key, &keys, link) {
    if (key->device == device) return 0;
  }

  key = kmalloc(sizeof(*key), GFP_KERNEL);
  if (key == NULL) return -ENOMEM;

  if (!registered) {
    result = misc_register(stack_device);
    if (result != 0) {
      kfree(key);
      return result;
    }
    registered = true;
  }

  key->device = usb_get_dev(device);
  list_add_tail(&key->link, &keys);
  down_write(&access);
  online = true;
  up_write(&access);
  pr_info("usb_stack: key %s inserted; /dev/int_stack available\n",
          dev_name(&device->dev));
  return 0;
}

static void disable_device(void) {
  /* Завершаем ранее начатые операции, затем запрещаем даже старые fd */
  down_write(&access);
  online = false;
  up_write(&access);

  /* misc open держит внутренний mutex: нельзя вызывать это под access */
  if (registered) {
    misc_deregister(stack_device);
    registered = false;
  }
}

static void remove_key(struct usb_device *device) {
  struct Key *key, *next;

  list_for_each_entry_safe(key, next, &keys, link) {
    if (key->device != device) continue;
    list_del(&key->link);
    usb_put_dev(key->device);
    kfree(key);
    if (list_empty(&keys)) disable_device();
    pr_info("usb_stack: key removed; stack retained\n");
    break;
  }
}

static int key_event(struct notifier_block *block, unsigned long event, void *data) {
  int result = 0;

  mutex_lock(&events);
  if (event == USB_DEVICE_ADD) result = add_key(data);
  else if (event == USB_DEVICE_REMOVE) remove_key(data);
  mutex_unlock(&events);
  if (result != 0) pr_err("usb_stack: could not enable device: %d\n", result);
  return NOTIFY_OK;
}

static struct notifier_block key_notifier = {
  .notifier_call = key_event,
};

static int existing_key(struct usb_device *device, void *data) {
  int result;

  mutex_lock(&events);
  result = add_key(device);
  mutex_unlock(&events);
  return result;
}

int usb_key_start(struct miscdevice *device) {
  int result;

  stack_device = device;
  /* Сначала подписка, затем обход: события и обход дедуплицируются по udev */
  usb_register_notify(&key_notifier);
  result = usb_for_each_dev(NULL, existing_key);
  if (result != 0) usb_key_stop();
  return result;
}

void usb_key_stop(void) {
  struct Key *key, *next;

  usb_unregister_notify(&key_notifier);
  mutex_lock(&events);
  disable_device();
  list_for_each_entry_safe(key, next, &keys, link) {
    list_del(&key->link);
    usb_put_dev(key->device);
    kfree(key);
  }
  mutex_unlock(&events);
}
