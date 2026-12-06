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

static EFI_STATUS read_file(EFI_FILE *root, CHAR16 *path, UINTN limit,
			    void **content, UINTN *size)
{
	EFI_FILE *file;
	EFI_STATUS status;
	UINT64 length;

	*content = NULL;
	status = root->Open(root, &file, path, EFI_FILE_MODE_READ, 0);
	if (EFI_ERROR(status))
		return status;
	status = file->SetPosition(file, ~(UINT64)0);
	if (!EFI_ERROR(status))
		status = file->GetPosition(file, &length);
	if (!EFI_ERROR(status))
		status = file->SetPosition(file, 0);
	if (!EFI_ERROR(status)) {
		if (!length || length > limit) {
			status = EFI_BAD_BUFFER_SIZE;
		} else {
			*size = length;
			*content = AllocatePool(*size);
			if (!*content)
				status = EFI_OUT_OF_RESOURCES;
			else {
				status = file->Read(file, size, *content);
				if (!EFI_ERROR(status) && *size != length)
					status = EFI_BAD_BUFFER_SIZE;
			}
		}
	}
	file->Close(file);
	if (EFI_ERROR(status) && *content) {
		FreePool(*content);
		*content = NULL;
	}
	return status;
}

static const void *load_dtb(EFI_FILE *root, CHAR16 *path, const unsigned char *expected,
			    const void *firmware_fdt, void **fit, const char **name)
{
	UINTN size;
	unsigned char digest[SHA256_DIGEST_LENGTH];
	const void *selected = NULL;

	if (EFI_ERROR(read_file(root, path, MAX_FIT_SIZE, fit, &size)))
		return NULL;
	if (!fdt_check_full(*fit, size) && SHA256(*fit, size, digest) &&
	    !memcmp(digest, expected, sizeof(digest)))
		selected = choose_dtb(*fit, firmware_fdt, name);
	if (!selected) {
		FreePool(*fit);
		*fit = NULL;
	}
	return selected;
}

#ifdef SPROUT_LOCAL_DTBS
#define MAX_BUNDLE_NAME 171
#define ESP_DTB_DIRECTORY L"\\EFI\\embeddedts\\"

static int hex_digit(unsigned char c)
{
	if (c >= '0' && c <= '9')
		return c - '0';
	if (c >= 'a' && c <= 'f')
		return c - 'a' + 10;
	return -1;
}

static BOOLEAN bundle_digest(const char *name, UINTN length, unsigned char *digest)
{
	UINTN i, end;

	if (length < 76 || length > MAX_BUNDLE_NAME ||
	    memcmp(name, "linux-", 6) || memcmp(name + length - 4, ".itb", 4) ||
	    name[6] < '0' || name[6] > '9')
		return FALSE;
	end = length - 69;
	if (name[end] != '-')
		return FALSE;
	for (i = 6; i < end; i++) {
		unsigned char c = name[i];

		if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
		      (c >= '0' && c <= '9') || c == '.' || c == '+' || c == '~' || c == '-'))
			return FALSE;
	}
	for (i = 0; i < SHA256_DIGEST_LENGTH; i++) {
		int high = hex_digit(name[end + 1 + 2 * i]);
		int low = hex_digit(name[end + 2 + 2 * i]);

		if (high < 0 || low < 0)
			return FALSE;
		digest[i] = (high << 4) | low;
	}
	return TRUE;
}

static const void *load_local_dtb(EFI_FILE *root, const void *firmware_fdt,
				  void **fit, const char **name)
{
	UINT8 secure_boot;
	UINTN variable_size = sizeof(secure_boot), size, offset = 0;
	void *selector;
	const char *contents;
	const void *selected = NULL;
	unsigned int entry;

	/* The local selector provides integrity only. Require SecureBoot=0. */
	if (RT->GetVariable(L"SecureBoot", &EfiGlobalVariable, NULL, &variable_size,
			    &secure_boot) != EFI_SUCCESS ||
	    variable_size != sizeof(secure_boot) || secure_boot)
		return NULL;
	if (EFI_ERROR(read_file(root, L"\\EFI\\embeddedts\\dtbs.conf",
				2 * (MAX_BUNDLE_NAME + 1), &selector, &size)))
		return NULL;
	contents = selector;
	for (entry = 0; entry < 2 && offset < size; entry++) {
		const char *line = contents + offset;
		const char *newline = memchr(line, '\n', size - offset);
		UINTN length = newline ? (UINTN)(newline - line) : size - offset;
		unsigned char digest[SHA256_DIGEST_LENGTH];
		const UINTN prefix = sizeof(ESP_DTB_DIRECTORY) / sizeof(CHAR16) - 1;
		CHAR16 path[sizeof(ESP_DTB_DIRECTORY) / sizeof(CHAR16) + MAX_BUNDLE_NAME] =
			ESP_DTB_DIRECTORY;
		UINTN i;

		offset += length + 1;
		if (!bundle_digest(line, length, digest))
			continue;
		for (i = 0; i < length; i++)
			path[prefix + i] = (unsigned char)line[i];
		path[prefix + length] = 0;
		selected = load_dtb(root, path, digest, firmware_fdt, fit, name);
		if (selected) {
			Print(L"embeddedTS local DT FIT: %s\r\n", path + prefix);
			break;
		}
	}
	FreePool(selector);
	return selected;
}
#endif

EFI_STATUS EFIAPI efi_main(EFI_HANDLE image, EFI_SYSTEM_TABLE *table)
{
	EFI_LOADED_IMAGE *loaded;
	EFI_FILE *root;
	EFI_HANDLE shim = NULL;
	EFI_DEVICE_PATH *shim_path;
	EFI_STATUS status;
	struct dt_fixup *fixup;
	void *firmware_fdt = NULL;
	void *fit = NULL;
	void *selected_copy = NULL;
	const void *selected = NULL;
	const char *selected_name;
	UINTN capacity;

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
#ifdef SPROUT_LOCAL_DTBS
	selected = load_local_dtb(root, firmware_fdt, &fit, &selected_name);
#endif
	if (!selected)
		selected = load_dtb(root, L"\\EFI\\embeddedts\\tsimx6ul-dtbs.itb",
				    expected_digest, firmware_fdt, &fit, &selected_name);
	root->Close(root);
	if (!selected) {
		status = EFI_SECURITY_VIOLATION;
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
	if (fit)
		FreePool(fit);
	if (EFI_ERROR(status))
		Print(L"embeddedTS DT boot failed: %r\r\n", status);
	return status;
}
