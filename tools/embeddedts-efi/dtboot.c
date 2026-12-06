/* SPDX-License-Identifier: BSD-2-Clause */
#include <efi.h>
#include <efilib.h>
#include <libfdt.h>
extern unsigned char *SHA256(const unsigned char *, size_t, unsigned char *);
#define SHA256_DIGEST_LENGTH 32
#include "dtb_digest.h"

#define MAX_FIT_SIZE (8U * 1024U * 1024U)
#define FIXUP_AND_RESERVE 3

static EFI_GUID fdt_guid = {0xb1b621d5,0xf19c,0x41a5,{0x83,0x0b,0xd9,0x15,0x2c,0x69,0xaa,0xe0}};
static EFI_GUID fixup_guid = {0xe617d64c,0xfe08,0x46da,{0xf4,0xdc,0xbb,0xd5,0x87,0x0c,0x73,0x00}};

struct dt_fixup {
	UINT64 revision;
	EFI_STATUS (EFIAPI *fixup)(struct dt_fixup *, VOID *, UINTN *, UINT32);
};

static const char *string_property(const void *fdt, int node, const char *name)
{
	int size;
	const char *value = fdt_getprop(fdt, node, name, &size);
	return value && size > 0 && memchr(value, 0, (size_t)size) ? value : NULL;
}

static const void *choose_dtb(const void *fit, const void *firmware_fdt,
			      const char **selected_name)
{
	int images = fdt_path_offset(fit, "/images");
	int node;
	const char *firmware_model = string_property(firmware_fdt, 0, "model");
	const char *revision = string_property(firmware_fdt, 0, "technologic,pcb-revision");
	const char *firmware_compatible = string_property(firmware_fdt, 0, "compatible");
	const char *expected = NULL;
	const void *selected = NULL;

	if (images < 0 || !firmware_model || !firmware_compatible)
		return NULL;

	if (!strcmp(firmware_compatible, "technologic,ts7250v3") && revision) {
		expected = revision[0] == 'A' ? "imx6ul-ts7250v3-reva" : "imx6ul-ts7250v3";
	} else if (!strcmp(firmware_compatible, "technologic,ts7100") ||
		   !strcmp(firmware_compatible, "technologic,ts7100z")) {
		int chosen = fdt_path_offset(firmware_fdt, "/chosen");
		int size;
		const fdt32_t *io_model = fdt_getprop(firmware_fdt, chosen, "io-model", &size);

		/* The firmware uses a common control tree and publishes the strap ID. */
		if (io_model && size == sizeof(*io_model)) {
			switch (fdt32_to_cpu(*io_model)) {
			case 1:
				expected = "imx6ul-ts7100-1";
				firmware_compatible = "technologic,ts7100z";
				break;
			case 3:
				expected = "imx6ul-ts7100-3";
				firmware_compatible = "technologic,ts7100";
				break;
			default:
				return NULL;
			}
		}
	}

	fdt_for_each_subnode(node, fit, images) {
		int size;
		const void *data = fdt_getprop(fit, node, "data", &size);
		const char *name = fdt_get_name(fit, node, NULL);
		const char *model, *compatible;
		void *dtb;
		BOOLEAN match = FALSE;

		if (!data || size <= 0)
			continue;
		/* FDT properties are 4-byte aligned, while a DTB requires 8 bytes. */
		dtb = AllocatePool(size);
		if (!dtb)
			return NULL;
		memmove(dtb, data, size);
		if (!fdt_check_full(dtb, size)) {
			model = string_property(dtb, 0, "model");
			compatible = string_property(dtb, 0, "compatible");
			if (model && compatible && !strcmp(compatible, firmware_compatible))
				match = expected ? !strcmp(name, expected) : !strcmp(firmware_model, model);
		}
		FreePool(dtb);
		if (!match)
			continue;
		if (selected)
			return NULL;
		selected = data;
		*selected_name = name;
	}
	return selected;
}

EFI_STATUS EFIAPI efi_main(EFI_HANDLE image, EFI_SYSTEM_TABLE *table)
{
	EFI_LOADED_IMAGE *loaded;
	EFI_FILE *root, *file;
	UINT64 file_size;
	EFI_HANDLE shim = NULL;
	EFI_DEVICE_PATH *shim_path;
	EFI_STATUS status;
	struct dt_fixup *fixup;
	void *firmware_fdt = NULL;
	void *fit = NULL;
	void *selected_copy = NULL;
	const void *selected;
	const char *selected_name;
	UINTN size, capacity;
	unsigned char digest[SHA256_DIGEST_LENGTH];

	InitializeLib(image, table);
	status = BS->HandleProtocol(image, &LoadedImageProtocol, (void **)&loaded);
	if (EFI_ERROR(status))
		return status;
	status = LibGetSystemConfigurationTable(&fdt_guid, &firmware_fdt);
	if (EFI_ERROR(status) || !firmware_fdt || fdt_check_header(firmware_fdt))
		return EFI_NOT_FOUND;
	root = LibOpenRoot(loaded->DeviceHandle);
	if (!root)
		return EFI_NOT_FOUND;
	status = root->Open(root, &file, L"\\EFI\\embeddedts\\tsimx6ul-dtbs.itb", EFI_FILE_MODE_READ, 0);
	if (EFI_ERROR(status)) {
		root->Close(root);
		return status;
	}
	status = file->SetPosition(file, ~(UINT64)0);
	if (!EFI_ERROR(status))
		status = file->GetPosition(file, &file_size);
	if (!EFI_ERROR(status))
		status = file->SetPosition(file, 0);
	if (EFI_ERROR(status) || !file_size || file_size > MAX_FIT_SIZE) {
		file->Close(file);
		root->Close(root);
		Print(L"embeddedTS DT FIT size query failed: %r\r\n", status);
		return EFI_BAD_BUFFER_SIZE;
	}
	size = file_size;
	fit = AllocatePool(size);
	if (!fit) {
		file->Close(file);
		root->Close(root);
		return EFI_OUT_OF_RESOURCES;
	}
	capacity = size;
	status = file->Read(file, &capacity, fit);
	file->Close(file);
	root->Close(root);
	if (EFI_ERROR(status) || capacity != size || fdt_check_full(fit, size) ||
	    !SHA256(fit, size, digest) || memcmp(digest, expected_digest, sizeof(digest))) {
		status = EFI_SECURITY_VIOLATION;
		goto done;
	}
	selected = choose_dtb(fit, firmware_fdt, &selected_name);
	if (!selected) {
		status = EFI_NOT_FOUND;
		goto done;
	}
	capacity = fdt_totalsize(selected) + 32768;
	selected_copy = AllocatePool(capacity);
	if (!selected_copy) {
		status = EFI_OUT_OF_RESOURCES;
		goto done;
	}
	memmove(selected_copy, selected, fdt_totalsize(selected));
	if (fdt_open_into(selected_copy, selected_copy, capacity)) {
		status = EFI_LOAD_ERROR;
		goto done;
	}
	status = BS->LocateProtocol(&fixup_guid, NULL, (VOID **)&fixup);
	if (EFI_ERROR(status))
		goto done;
	status = fixup->fixup(fixup, selected_copy, &capacity, FIXUP_AND_RESERVE);
	if (EFI_ERROR(status))
		goto done;
	status = BS->InstallConfigurationTable(&fdt_guid, selected_copy);
	if (EFI_ERROR(status))
		goto done;
	Print(L"embeddedTS DT FIT verified and installed. Loading shim.\r\n");
	Print(L"embeddedTS DT FIT selection: %a\r\n", selected_name);
	shim_path = FileDevicePath(loaded->DeviceHandle, L"\\EFI\\debian\\shimarm.efi");
	if (!shim_path) {
		status = EFI_OUT_OF_RESOURCES;
	} else {
		status = BS->LoadImage(FALSE, image, shim_path, NULL, 0, &shim);
		FreePool(shim_path);
		if (!EFI_ERROR(status))
			status = BS->StartImage(shim, NULL, NULL);
	}
	BS->InstallConfigurationTable(&fdt_guid, firmware_fdt);
done:
	if (selected_copy)
		FreePool(selected_copy);
	FreePool(fit);
	if (EFI_ERROR(status))
		Print(L"embeddedTS DT boot failed: %r\r\n", status);
	return status;
}
