#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <SystemConfiguration/CaptiveNetwork.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <CoreTelephony/CTCarrier.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <ifaddrs.h>
#import <string.h>

extern void MSHookFunction(void *symbol, void *replace, void **result);

typedef struct {
    NSString *mode;     // "5g", "wifi", "off"
    NSString *carrier;  // e.g. "T-Mobile"
    NSString *mcc;      // e.g. "310"
    NSString *mnc;      // e.g. "260"
    NSString *iso;      // e.g. "us"
    NSString *rat;      // e.g. "CTRadioAccessTechnologyNR"
} wm_net_cfg_t;

static wm_net_cfg_t read_net_cfg(void) {
    wm_net_cfg_t cfg;
    cfg.mode = @"off";
    cfg.carrier = @"T-Mobile";
    cfg.mcc = @"310";
    cfg.mnc = @"260";
    cfg.iso = @"us";
    cfg.rat = @"CTRadioAccessTechnologyNR";

    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"wmnet_mode.txt"];
    NSString *s = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
    if (!s.length) {
        s = [NSString stringWithContentsOfFile:@"/var/tmp/wmnet_mode.txt" encoding:NSUTF8StringEncoding error:nil];
    }
    if (!s.length) return cfg;
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSArray<NSString *> *parts = [s componentsSeparatedByString:@"|"];
    NSString *m = parts.count > 0 ? [parts[0] lowercaseString] : @"off";
    if ([m isEqualToString:@"5g"] || [m isEqualToString:@"cellular"]) cfg.mode = @"5g";
    else if ([m isEqualToString:@"wifi"]) cfg.mode = @"wifi";
    else cfg.mode = @"off";

    if (parts.count > 1 && parts[1].length) cfg.carrier = parts[1];
    if (parts.count > 2 && parts[2].length) cfg.mcc = parts[2];
    if (parts.count > 3 && parts[3].length) cfg.mnc = parts[3];
    if (parts.count > 4 && parts[4].length) cfg.iso = parts[4];
    if (parts.count > 5 && parts[5].length) cfg.rat = parts[5];
    return cfg;
}

static bool (*orig_nw_path_uses_interface_type)(void *, int) = NULL;
static bool hook_nw_path_uses_interface_type(void *path, int type) {
    if (type == 0) return false;
    NSString *mode = read_net_cfg().mode;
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
        NSString *mode = read_net_cfg().mode;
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
        NSString *mode = read_net_cfg().mode;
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
    NSString *mode = read_net_cfg().mode;
    if ([mode isEqualToString:@"5g"]) return NULL;
    return orig_CNCopyCurrentNetworkInfo ? orig_CNCopyCurrentNetworkInfo(interfaceName) : NULL;
}

// --- CTTelephonyNetworkInfo ---
static NSDictionary *(*orig_serviceRAT)(id, SEL) = NULL;
static NSDictionary *hook_serviceRAT(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) {
        return @{ @"0000000100000001": cfg.rat };
    }
    if ([cfg.mode isEqualToString:@"wifi"]) {
        return @{};
    }
    return orig_serviceRAT ? orig_serviceRAT(self, _cmd) : @{};
}

static NSString *(*orig_currentRAT)(id, SEL) = NULL;
static NSString *hook_currentRAT(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) return cfg.rat;
    if ([cfg.mode isEqualToString:@"wifi"]) return nil;
    return orig_currentRAT ? orig_currentRAT(self, _cmd) : nil;
}

static NSString *(*orig_dataSid)(id, SEL) = NULL;
static NSString *hook_dataSid(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) return @"0000000100000001";
    return orig_dataSid ? orig_dataSid(self, _cmd) : nil;
}

static id (*orig_subProvider)(id, SEL) = NULL;
static id hook_subProvider(id self, SEL _cmd) {
    id r = orig_subProvider ? orig_subProvider(self, _cmd) : nil;
    if (!r && [read_net_cfg().mode isEqualToString:@"5g"]) {
        Class c = objc_getClass("CTCarrier");
        if (c) r = [[c alloc] init];
    }
    return r;
}

static NSDictionary *(*orig_serviceSubProviders)(id, SEL) = NULL;
static NSDictionary *hook_serviceSubProviders(id self, SEL _cmd) {
    NSDictionary *d = orig_serviceSubProviders ? orig_serviceSubProviders(self, _cmd) : nil;
    if ((!d || ![d isKindOfClass:[NSDictionary class]] || !d.count) &&
        [read_net_cfg().mode isEqualToString:@"5g"]) {
        Class c = objc_getClass("CTCarrier");
        id car = c ? [[c alloc] init] : nil;
        if (car) return @{ @"0000000100000001": car };
    }
    return d;
}

// --- CTCarrier ---
static NSString *(*orig_carrierName)(id, SEL) = NULL;
static NSString *hook_carrierName(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) return cfg.carrier;
    return orig_carrierName ? orig_carrierName(self, _cmd) : nil;
}

static NSString *(*orig_carrierMCC)(id, SEL) = NULL;
static NSString *hook_carrierMCC(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) return cfg.mcc;
    return orig_carrierMCC ? orig_carrierMCC(self, _cmd) : nil;
}

static NSString *(*orig_carrierMNC)(id, SEL) = NULL;
static NSString *hook_carrierMNC(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) return cfg.mnc;
    return orig_carrierMNC ? orig_carrierMNC(self, _cmd) : nil;
}

static NSString *(*orig_carrierISO)(id, SEL) = NULL;
static NSString *hook_carrierISO(id self, SEL _cmd) {
    wm_net_cfg_t cfg = read_net_cfg();
    if ([cfg.mode isEqualToString:@"5g"]) return cfg.iso;
    return orig_carrierISO ? orig_carrierISO(self, _cmd) : nil;
}

static BOOL (*orig_carrierVOIP)(id, SEL) = NULL;
static BOOL hook_carrierVOIP(id self, SEL _cmd) {
    if ([read_net_cfg().mode isEqualToString:@"5g"]) return YES;
    return orig_carrierVOIP ? orig_carrierVOIP(self, _cmd) : YES;
}

__attribute__((constructor))
static void wmnettype_init(void) {
    void *nw = dlopen("/System/Library/Frameworks/Network.framework/Network", RTLD_NOW);
    void *p_nw = nw ? dlsym(nw, "nw_path_uses_interface_type") : dlsym(RTLD_DEFAULT, "nw_path_uses_interface_type");
    if (p_nw) MSHookFunction(p_nw, (void *)hook_nw_path_uses_interface_type, (void **)&orig_nw_path_uses_interface_type);

    void *sc = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_NOW);
    void *p_sc = sc ? dlsym(sc, "SCNetworkReachabilityGetFlags") : dlsym(RTLD_DEFAULT, "SCNetworkReachabilityGetFlags");
    if (p_sc) MSHookFunction(p_sc, (void *)hook_SCNetworkReachabilityGetFlags, (void **)&orig_SCNetworkReachabilityGetFlags);

    MSHookFunction((void *)getifaddrs, (void *)hook_getifaddrs, (void **)&orig_getifaddrs);

    void *p_cn = sc ? dlsym(sc, "CNCopyCurrentNetworkInfo") : dlsym(RTLD_DEFAULT, "CNCopyCurrentNetworkInfo");
    if (p_cn) MSHookFunction(p_cn, (void *)hook_CNCopyCurrentNetworkInfo, (void **)&orig_CNCopyCurrentNetworkInfo);

    Class ctCls = objc_getClass("CTTelephonyNetworkInfo");
    if (ctCls) {
        Method m1 = class_getInstanceMethod(ctCls, @selector(serviceCurrentRadioAccessTechnology));
        if (m1) orig_serviceRAT = (NSDictionary *(*)(id, SEL))method_setImplementation(m1, (IMP)hook_serviceRAT);

        Method m2 = class_getInstanceMethod(ctCls, @selector(currentRadioAccessTechnology));
        if (m2) orig_currentRAT = (NSString *(*)(id, SEL))method_setImplementation(m2, (IMP)hook_currentRAT);

        Method m3 = class_getInstanceMethod(ctCls, @selector(dataServiceIdentifier));
        if (m3) orig_dataSid = (NSString *(*)(id, SEL))method_setImplementation(m3, (IMP)hook_dataSid);

        Method m4 = class_getInstanceMethod(ctCls, @selector(subscriberCellularProvider));
        if (m4) orig_subProvider = (id (*)(id, SEL))method_setImplementation(m4, (IMP)hook_subProvider);

        Method m5 = class_getInstanceMethod(ctCls, @selector(serviceSubscriberCellularProviders));
        if (m5) orig_serviceSubProviders = (NSDictionary *(*)(id, SEL))method_setImplementation(m5, (IMP)hook_serviceSubProviders);
    }

    Class carCls = objc_getClass("CTCarrier");
    if (carCls) {
        Method c1 = class_getInstanceMethod(carCls, @selector(carrierName));
        if (c1) orig_carrierName = (NSString *(*)(id, SEL))method_setImplementation(c1, (IMP)hook_carrierName);

        Method c2 = class_getInstanceMethod(carCls, @selector(mobileCountryCode));
        if (c2) orig_carrierMCC = (NSString *(*)(id, SEL))method_setImplementation(c2, (IMP)hook_carrierMCC);

        Method c3 = class_getInstanceMethod(carCls, @selector(mobileNetworkCode));
        if (c3) orig_carrierMNC = (NSString *(*)(id, SEL))method_setImplementation(c3, (IMP)hook_carrierMNC);

        Method c4 = class_getInstanceMethod(carCls, @selector(isoCountryCode));
        if (c4) orig_carrierISO = (NSString *(*)(id, SEL))method_setImplementation(c4, (IMP)hook_carrierISO);

        Method c5 = class_getInstanceMethod(carCls, @selector(allowsVOIP));
        if (c5) orig_carrierVOIP = (BOOL (*)(id, SEL))method_setImplementation(c5, (IMP)hook_carrierVOIP);
    }
}
