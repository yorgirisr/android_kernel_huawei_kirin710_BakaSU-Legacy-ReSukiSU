#ifndef __RESUKISU_LEGACY_COMPAT_H
#define __RESUKISU_LEGACY_COMPAT_H

/*
 * Force-included for this kernel's Linux 4.9 tree.  Upstream ReSukiSU targets
 * newer kernels, but the helpers below only wrap APIs whose signatures changed
 * after 4.9, so they can remain active for newer sources without changing their
 * behaviour.
 */
#include <linux/version.h>
#include <linux/fs.h>
#include <linux/highmem.h>
#include <linux/sched.h>
#include <linux/task_work.h>
#include <linux/uaccess.h>

#ifndef __NR_clone3
#define __NR_clone3 (-1)
#endif

#ifndef MODULE_IMPORT_NS
#define MODULE_IMPORT_NS(namespace)
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 14, 0)
static inline ssize_t
ksu_legacy_kernel_read(struct file *file, void *buf, size_t count, loff_t *pos)
{
	loff_t offset = pos ? *pos : 0;
	ssize_t ret = kernel_read(file, offset, (char *)buf, count);

	if (pos && ret > 0)
		*pos = offset + ret;
	return ret;
}
#define kernel_read ksu_legacy_kernel_read

static inline ssize_t
ksu_legacy_kernel_write(struct file *file, const void *buf, size_t count,
			loff_t *pos)
{
	loff_t offset = pos ? *pos : 0;
	ssize_t ret = kernel_write(file, buf, count, offset);

	if (pos && ret > 0)
		*pos = offset + ret;
	return ret;
}
#define kernel_write ksu_legacy_kernel_write
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 8, 0)
#ifndef TWA_RESUME
#define TWA_RESUME true
#endif

static inline int
ksu_legacy_task_work_add(struct task_struct *task, struct callback_head *work,
			 int notify)
{
	return task_work_add(task, work, true);
}
#define task_work_add ksu_legacy_task_work_add
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 8, 0)
static inline long
ksu_legacy_strncpy_from_user_nofault(char *dst,
				     const void __user *unsafe_addr,
				     long count)
{
	mm_segment_t old_fs = get_fs();
	long ret;

	if (unlikely(count <= 0))
		return 0;

	set_fs(USER_DS);
	pagefault_disable();
	ret = strncpy_from_user(dst, unsafe_addr, count);
	pagefault_enable();
	set_fs(old_fs);

	if (ret >= count) {
		ret = count;
		dst[ret - 1] = '\0';
	} else if (ret > 0) {
		ret++;
	}

	return ret;
}
#define strncpy_from_user_nofault ksu_legacy_strncpy_from_user_nofault

static inline unsigned long
ksu_legacy_copy_from_user_nofault(void *dst, const void __user *src,
				  unsigned long count)
{
	mm_segment_t old_fs = get_fs();
	unsigned long ret;

	set_fs(USER_DS);
	pagefault_disable();
	ret = copy_from_user(dst, src, count);
	pagefault_enable();
	set_fs(old_fs);

	return ret;
}
#define copy_from_user_nofault ksu_legacy_copy_from_user_nofault
#endif

#endif /* __RESUKISU_LEGACY_COMPAT_H */
