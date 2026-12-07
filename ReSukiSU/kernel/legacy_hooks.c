#include <linux/err.h>
#include <linux/falloc.h>
#include <linux/fs.h>
#include <linux/namei.h>
#include <linux/sched.h>
#include <linux/uaccess.h>

#include "allowlist.h"
#include "app_profile.h"
#include "klog.h"
#include "ksud.h"
#include "selinux/selinux.h"
#include "sucompat.h"

#ifdef CONFIG_KSU_DEBUG
bool ksu_debug_is_manager_package_uid(uid_t target_uid);

static bool is_debug_manager_caller(uid_t uid)
{
	if (ksu_debug_is_manager_package_uid(uid))
		return true;

	/* current->comm is truncated to 15 characters on Linux. */
	return !strncmp(current->comm, "com.sukisu.ultr", 15) ||
	       !strcmp(current->comm, "libksud.so");
}
#endif

/*
 * The Nova 3i kernel used KernelSU 0.6.x manual hook names.  Keep those ABI
 * points stable while routing them to ReSukiSU 4.x's newer handlers.
 */
int ksu_handle_execveat_sucompat(int *fd, struct filename **filename_ptr,
				 void *argv, void *envp, int *flags);

int ksu_handle_execveat(int *fd, struct filename **filename_ptr, void *argv,
			void *envp, int *flags)
{
	int ret;

	ret = ksu_handle_execveat_ksud(fd, filename_ptr, argv, envp, flags);
	ksu_handle_execveat_sucompat(fd, filename_ptr, argv, envp, flags);
	return ret;
}

int ksu_handle_execveat_sucompat(int *fd, struct filename **filename_ptr,
				 void *argv, void *envp, int *flags)
{
	struct filename *filename;
	static const char su[] = "/system/bin/su";
	static const char ksud[] = KSUD_PATH;

	if (unlikely(!filename_ptr))
		return 0;

	filename = *filename_ptr;
	if (IS_ERR_OR_NULL(filename) || unlikely(!filename->name))
		return 0;

	/*
	 * init starts ksud with `exec u:r:su:s0 root -- /data/adb/ksud ...`.
	 * /data is mounted nosuid, and SELinux refuses an init -> su domain
	 * change on a nosuid mount unless the task is already in the su domain
	 * (check_nnp_nosuid() -> security_bounded_transition() -> -EACCES).
	 * Tracepoint builds handle this in ksu_handle_init_mark_tracker(), but
	 * CONFIG_KSU_MANUAL_HOOK compiles that branch out, so do it here before
	 * do_execveat_common() reaches selinux_bprm_set_creds().
	 */
	if (!strcmp(filename->name, ksud) && current->pid != 1 &&
	    is_init(current_cred())) {
		pr_info("init exec ksud: escape to su domain, pid %d\n",
			current->pid);
		escape_to_root_for_init();
		return 0;
	}

	if (memcmp(filename->name, su, sizeof(su)))
		return 0;
#ifdef CONFIG_KSU_DEBUG
	if (!ksu_is_allow_uid_for_current(current_uid().val) &&
	    !is_debug_manager_caller(current_uid().val))
#else
	if (!ksu_is_allow_uid_for_current(current_uid().val))
#endif
		return 0;

	pr_info("do_execveat_common su found\n");
	memcpy((void *)filename->name, ksud, sizeof(ksud));
	escape_with_root_profile();
	return 0;
}
