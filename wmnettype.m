#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <SystemConfiguration/CaptiveNetwork.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <ifaddrs.h>
#import <string.h>
#import <notify.h>

typedef void (*MSHookFunction_t)(void *sym, void *rep, void **orig);
static MSHookFunction_t g_MSHook = NULL;

static int g_notify_token = -1;

static NSString *read_net_mode(void) {
    if (g_notify_token < 0) {
        notify_register_check("com.wallmark.supernet.mode", &g_notify_token);
    }
    if (g_notify_token >= 0) {
        uint64_t state = 0;
        if (notify_get_state(g_notify_token, &state) == NOTIFY_STATUS_OK) {
            if (state == 1) return @"5g";
            if (state == 2) return @"wifi";
            return @"off";
        }
    }
    return @"off";
}

static bool (*orig_nw_path_uses_interface_type)(void *, int) = NULL;
static bool hook_nw_path_uses_interface_type(void *path, int type) {
    if (type == 0) return false;
    NSString *mode = read_net_mode();
    if ([mode isEqualToString:@"5g"]) {
        if (type == 2) return true;
        if (type == 1) return false;
    } else if ([mode isEqualToString:@"wifi"]) {
        if (type == 1) return true;
        if (type == 2) return false;
    }
    return orig_nw_path_uses_interface_type ? orig_nw_path_uses_interface_type(path, type) : false;
}

static Boolean (*orig_SCNetworkReachabilityGetFlags)(void *, uint32_t *) = NULL;
static Boolean hook_SCNetworkReachabilityGetFlags(void *target, uint32_t *flags) {
    Boolean ok = orig_SCNetworkReachabilityGetFlags ? orig_SCNetworkReachabilityGetFlags(target, flags) : false;
    if (ok && flags) {
        NSString *mode = read_net_mode();
        const uint32_t kIsWWAN = (1u << 18);
        if ([mode isEqualToString:@"5g"]) {
            *flags |= kIsWWAN;
        } else if ([mode isEqualToString:@"wifi"]) {
            *flags &= ~kIsWWAN;
        }
    }
    return ok;
}

static int (*orig_getifaddrs)(struct ifaddrs **) = NULL;
static int hook_getifaddrs(struct ifaddrs **ifap) {
    int r = orig_getifaddrs ? orig_getifaddrs(ifap) : -1;
    if (r == 0 && ifap && *ifap) {
        NSString *mode = read_net_mode();
        struct ifaddrs *prev = NULL, *cur = *ifap;
        while (cur) {
            struct ifaddrs *next = cur->ifa_next;
            const char *n = cur->ifa_name;
            BOOL hide = NO;
            if (n) {
                if (!strncmp(n, "utun", 4) || !strncmp(n, "ipsec", 5) || !strncmp(n, "ppp", 3)) {
                    hide = YES;
                } else if ([mode isEqualToString:@"5g"] && !strncmp(n, "en0", 3)) {
                    hide = YES;
                } else if ([mode isEqualToString:@"wifi"] && !strncmp(n, "pdp_ip", 6)) {
                    hide = YES;
                }
            }
            if (hide) {
                if (prev) prev->ifa_next = next;
                else *ifap = next;
            } else {
                prev = cur;
            }
            cur = next;
        }
    }
    return r;
}

static CFDictionaryRef (*orig_CNCopyCurrentNetworkInfo)(CFStringRef) = NULL;
static CFDictionaryRef hook_CNCopyCurrentNetworkInfo(CFStringRef interfaceName) {
    NSString *mode = read_net_mode();
    if ([mode isEqualToString:@"5g"]) return NULL;
    return orig_CNCopyCurrentNetworkInfo ? orig_CNCopyCurrentNetworkInfo(interfaceName) : NULL;
}

static NSDictionary *(*orig_serviceRAT)(id, SEL) = NULL;
static NSDictionary *hook_serviceRAT(id self, SEL _cmd) {
    NSString *mode = read_net_mode();
    if ([mode isEqualToString:@"5g"]) {
        return @{ @"0000000100000001": @"CTRadioAccessTechnologyNR" };
    }
    if ([mode isEqualToString:@"wifi"]) {
        return @{};
    }
    return orig_serviceRAT ? orig_serviceRAT(self, _cmd) : @{};
}

static NSString *(*orig_currentRAT)(id, SEL) = NULL;
static NSString *hook_currentRAT(id self, SEL _cmd) {
    NSString *mode = read_net_mode();
    if ([mode isEqualToString:@"5g"]) return @"CTRadioAccessTechnologyNR";
    if ([mode isEqualToString:@"wifi"]) return nil;
    return orig_currentRAT ? orig_currentRAT(self, _cmd) : nil;
}

static NSString *(*orig_dataSid)(id, SEL) = NULL;
static NSString *hook_dataSid(id self, SEL _cmd) {
    NSString *mode = read_net_mode();
    if ([mode isEqualToString:@"5g"]) return @"0000000100000001";
    return orig_dataSid ? orig_dataSid(self, _cmd) : nil;
}

__attribute__((constructor))
static void wmnettype_init(void) {
    notify_register_check("com.wallmark.supernet.mode", &g_notify_token);

    void *ms = dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (!ms) {
        void *h = dlopen("/usr/lib/libellekit.dylib", RTLD_NOW | RTLD_NOLOAD);
        if (h) ms = dlsym(h, "MSHookFunction");
    }
    g_MSHook = (MSHookFunction_t)ms;

    if (g_MSHook) {
        void *nw = dlsym(RTLD_DEFAULT, "nw_path_uses_interface_type");
        if (nw) g_MSHook(nw, (void *)hook_nw_path_uses_interface_type, (void **)&orig_nw_path_uses_interface_type);

        void *sc = dlsym(RTLD_DEFAULT, "SCNetworkReachabilityGetFlags");
        if (sc) g_MSHook(sc, (void *)hook_SCNetworkReachabilityGetFlags, (void **)&orig_SCNetworkReachabilityGetFlags);

        g_MSHook((void *)getifaddrs, (void *)hook_getifaddrs, (void **)&orig_getifaddrs);

        void *cn = dlsym(RTLD_DEFAULT, "CNCopyCurrentNetworkInfo");
        if (cn) g_MSHook(cn, (void *)hook_CNCopyCurrentNetworkInfo, (void **)&orig_CNCopyCurrentNetworkInfo);
    }

    Class ctCls = objc_getClass("CTTelephonyNetworkInfo");
    if (ctCls) {
        Method m1 = class_getInstanceMethod(ctCls, @selector(serviceCurrentRadioAccessTechnology));
        if (m1) orig_serviceRAT = (NSDictionary *(*)(id, SEL))method_setImplementation(m1, (IMP)hook_serviceRAT);

        Method m2 = class_getInstanceMethod(ctCls, @selector(currentRadioAccessTechnology));
        if (m2) orig_currentRAT = (NSString *(*)(id, SEL))method_setImplementation(m2, (IMP)hook_currentRAT);

        Method m3 = class_getInstanceMethod(ctCls, @selector(dataServiceIdentifier));
        if (m3) orig_dataSid = (NSString *(*)(id, SEL))method_setImplementation(m3, (IMP)hook_dataSid);
    }
}
