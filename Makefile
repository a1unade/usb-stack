ifneq ($(KERNELRELEASE),)
obj-m := usb_stack.o
usb_stack-y := src/stack/stack.o src/usb/usb.o
else
KDIR ?= /lib/modules/$(shell uname -r)/build
CC ?= cc
CPPFLAGS += -Isrc -D_POSIX_C_SOURCE=200809L
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Wpedantic -Werror
IMAGE ?= usb-stack
CONTAINER ?= usb-stack-lab

.PHONY: all module cli docker-build docker-run key-in key-out key-status docker-export clean
all: cli module

cli: kernel_stack
kernel_stack: src/kernel_stack.c src/stack/stack.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $< -o $@

module:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

docker-build:
	docker build -t $(IMAGE) .

docker-run:
	docker run --rm -it --name $(CONTAINER) $(IMAGE)

key-in:
	docker exec $(CONTAINER) python3 /opt/stack/usb-key.py insert

key-out:
	docker exec $(CONTAINER) python3 /opt/stack/usb-key.py remove

key-status:
	docker exec $(CONTAINER) python3 /opt/stack/usb-key.py status

docker-export:
	mkdir -p dist
	docker run --rm --entrypoint tar $(IMAGE) -C /opt/stack -czf - vmlinuz initramfs.cpio.gz usb_stack.ko kernel_stack kernel-version > dist/usb-stack-linux-amd64.tar.gz

clean:
	$(RM) kernel_stack
	@if [ -d "$(KDIR)" ]; then $(MAKE) -C $(KDIR) M=$(CURDIR) clean; fi
endif
