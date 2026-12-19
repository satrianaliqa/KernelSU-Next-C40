#include <linux/compiler.h>
#include <linux/version.h>
#if LINUX_VERSION_CODE >= KERNEL_VERSION(4, 11, 0)
#include <linux/sched/signal.h>
#endif
#include <linux/slab.h>
#include <linux/task_work.h>
#include <linux/thread_info.h>
#include <linux/seccomp.h>
#include <linux/printk.h>
#include <linux/sched.h>
#include <linux/string.h>
#include <linux/types.h>
#include <linux/uaccess.h>
#include <linux/uidgid.h>
#ifdef CONFIG_KSU_SUSFS
#include <linux/workqueue.h>
#include <linux/susfs_def.h>
#include "selinux/selinux.h"
#endif

#include "policy/app_profile.h"
#include "policy/allowlist.h"
#include "policy/app_profile.h"
#include "hook/setuid_hook.h"
#include "klog.h" // IWYU pragma: keep
#include "manager/manager_identity.h"
#include "infra/seccomp_cache.h"
#include "supercall/supercall.h"
#include "hook/hook_manager.h"
#include "feature/kernel_umount.h"
#include "compat/kernel_compat.h"

static inline void ksu_setuid_allow_seccomp(void)
{
#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 10, 0)
    if (current->seccomp.mode == SECCOMP_MODE_FILTER && current->seccomp.filter) {
        ksu_seccomp_allow_cache(current->seccomp.filter, __NR_reboot);
    }
#else
    disable_seccomp();
#endif
}

#ifdef CONFIG_KSU_SUSFS
extern struct work_struct susfs_extra_works;

static inline void ksu_handle_extra_susfs_work(void)
{
    if (work_pending(&susfs_extra_works))
        return;

    schedule_work(&susfs_extra_works);
}

static int handle_zygote_setresuid_common(uid_t ruid, bool is_zygote_next)
{
    // Check if spawned process is isolated service or webview_zygote first, and force to do umount if so
    if (is_isolated_process(ruid) || (ruid % PER_USER_RANGE) == WEBVIEW_ZYGOTE_UID) {
        susfs_set_current_proc_no_su();
        if (is_zygote_next)
            susfs_set_current_proc_umounted_for_zygote_next();
        goto do_umount;
    }

    // - Since ksu manager app uid is excluded in allow_list_arr, so ksu_uid_should_umount(manager_uid)
    //   will always return true; explicitly check if ruid belongs to ksu manager first.
    if (likely(ksu_is_manager_appid_valid()) && unlikely(is_uid_manager(ruid))) {
        ksu_setuid_allow_seccomp();
        pr_info("install fd for manager: %d\n", ruid);
        ksu_install_fd();
        return 0;
    }

    // - Check if spawned process is normal user app and needs to be umounted
    if (likely(is_appuid(ruid) && ksu_uid_should_umount(ruid))) {
        susfs_set_current_proc_no_su();
        if (is_zygote_next)
            susfs_set_current_proc_umounted_for_zygote_next();
        goto do_umount;
    }

    // Allow seccomp bypass/reboot for root-allowed apps since su disables seccomp anyway
    if (ksu_is_allow_uid_for_current(ruid)) {
        ksu_setuid_allow_seccomp();
        return 0;
    }

    // Process not umounted and root not allowed
    susfs_set_current_proc_no_su();
    return 0;

do_umount:
    // Do not umount in init namespace for zygote_next; for normal zygote,
    // defer TIF_PROC_UMOUNTED until after try_umount() so __lookup_mnt() still resolves KSU mounts.
    if (!is_zygote_next)
        ksu_handle_umount(current_uid().val, ruid);
    else
        susfs_set_current_proc_umounted();

    ksu_handle_extra_susfs_work();
    return 0;
}

int ksu_handle_setresuid(uid_t ruid, uid_t euid, uid_t suid)
{
    uid_t cur_uid = current_uid().val;

    if (cur_uid != 0)
        return 0;

    // Only handle processes spawned by zygote or zygote_next
    if (susfs_is_sid_equal(current_cred(), susfs_zygote_sid))
        return handle_zygote_setresuid_common(ruid, false);

    if (susfs_is_sid_equal(current_cred(), susfs_zygote_next_sid))
        return handle_zygote_setresuid_common(ruid, true);

    return 0;
}
#else
int ksu_handle_setresuid(uid_t old_uid, uid_t new_uid)
{
    // we rely on the fact that zygote always call setresuid(3) with same uids

    pr_info("handle_setresuid from %d to %d\n", old_uid, new_uid);

    if (unlikely(is_uid_manager(new_uid))) {

        ksu_setuid_allow_seccomp();

#ifdef KSU_KPROBES_HOOK
        ksu_set_task_tracepoint_flag(current);
#endif

        pr_info("install fd for manager: %d\n", new_uid);
        ksu_install_fd();
        return 0;
    }

    if (ksu_is_allow_uid_for_current(new_uid)) {
        ksu_setuid_allow_seccomp();

#ifdef KSU_KPROBES_HOOK
		ksu_set_task_tracepoint_flag(current);
#endif
	} else {
#ifdef KSU_KPROBES_HOOK
		ksu_clear_task_tracepoint_flag_if_needed(current);
#endif
    }

    // Handle kernel umount
    ksu_handle_umount(old_uid, new_uid);

    return 0;
}
#endif

void __init ksu_setuid_hook_init(void)
{
	ksu_kernel_umount_init();
}

void __exit ksu_setuid_hook_exit(void)
{
	pr_info("ksu_core_exit\n");
	ksu_kernel_umount_exit();
}