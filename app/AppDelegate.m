#import <UIKit/UIKit.h>
#import <CFNetwork/CFNetwork.h>
#import <sys/stat.h>
#import <unistd.h>
#import <dirent.h>
#import <fcntl.h>
#import <stdlib.h>
#import <string.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) UILabel *statusLabel;
@property (strong, nonatomic) UILabel *modeLabel;
@property (strong, nonatomic) UISegmentedControl *seg;
+ (void)applyNetConfig:(NSString *)cfgLine;
+ (int)runAutoDetectCLI;
@end

@implementation AppDelegate

static void write_file_0666(const char *path, const char *cstr, size_t clen, bool chown_mobile) {
    if (!path || !*path) return;
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0666);
    if (fd >= 0) {
        (void)write(fd, cstr, clen);
        close(fd);
        chmod(path, 0666);
        if (chown_mobile) {
            chown(path, 501, 501);
        }
    }
}

static int write_to_containers_root(const char *appsRoot, const char *cstr, size_t clen) {
    DIR *d = opendir(appsRoot);
    if (!d) return 0;
    int written = 0;
    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] == '.') continue;
        char metaPath[768];
        snprintf(metaPath, sizeof(metaPath), "%s/%s/.com.apple.mobile_container_manager.metadata.plist", appsRoot, ent->d_name);
        int mfd = open(metaPath, O_RDONLY);
        if (mfd < 0) continue;
        struct stat st;
        size_t cap = 16384;
        if (fstat(mfd, &st) == 0 && st.st_size > 0 && st.st_size < 262144) {
            cap = (size_t)st.st_size;
        }
        char *buf = (char *)malloc(cap + 1);
        if (!buf) {
            close(mfd);
            continue;
        }
        ssize_t n = read(mfd, buf, cap);
        close(mfd);
        if (n > 0) {
            buf[n] = '\0';
            if (memmem(buf, (size_t)n, "com.walmart.electronics", 23) != NULL) {
                char outPath[768];
                snprintf(outPath, sizeof(outPath), "%s/%s/tmp/wmnet_mode.txt", appsRoot, ent->d_name);
                write_file_0666(outPath, cstr, clen, true);
                written++;
            }
        }
        free(buf);
    }
    closedir(d);
    return written;
}

+ (void)applyNetConfig:(NSString *)cfgLine {
    const char *cstr = cfgLine.UTF8String ?: "off";
    size_t clen = strlen(cstr);

    // Write global fallback in both standard and RootHide /rootfs locations
    write_file_0666("/rootfs/private/var/tmp/wmnet_mode.txt", cstr, clen, false);
    write_file_0666("/var/tmp/wmnet_mode.txt", cstr, clen, false);

    // Scan both RootHide /rootfs container directory (bypasses AutoPatches jbroot redirect)
    // and standard rootless /private/var/mobile container directory.
    int count = write_to_containers_root("/rootfs/private/var/mobile/Containers/Data/Application", cstr, clen);
    if (count == 0) {
        write_to_containers_root("/private/var/mobile/Containers/Data/Application", cstr, clen);
    }
}

+ (NSString *)readActiveConfig {
    NSArray<NSString *> *candidates = @[
        @"/rootfs/private/var/tmp/wmnet_mode.txt",
        @"/var/tmp/wmnet_mode.txt"
    ];
    for (NSString *p in candidates) {
        NSString *s = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
        s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (s.length) return s;
    }
    // Also check Walmart container tmp directly
    const char *roots[] = {
        "/rootfs/private/var/mobile/Containers/Data/Application",
        "/private/var/mobile/Containers/Data/Application"
    };
    for (size_t r = 0; r < 2; r++) {
        DIR *d = opendir(roots[r]);
        if (!d) continue;
        struct dirent *ent;
        while ((ent = readdir(d)) != NULL) {
            if (ent->d_name[0] == '.') continue;
            char p[768];
            snprintf(p, sizeof(p), "%s/%s/tmp/wmnet_mode.txt", roots[r], ent->d_name);
            NSString *s = [NSString stringWithContentsOfFile:@(p) encoding:NSUTF8StringEncoding error:nil];
            s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (s.length) {
                closedir(d);
                return s;
            }
        }
        closedir(d);
    }
    return @"off";
}

+ (NSString *)carrierConfigForISP:(NSString *)isp org:(NSString *)org cc:(NSString *)cc {
    NSString *hay = [[NSString stringWithFormat:@"%@ %@", isp ?: @"", org ?: @""] lowercaseString];
    if ([hay containsString:@"t-mobile"] || [hay containsString:@"tmobile"] || [hay containsString:@"sprint"] ||
        [hay containsString:@"metro"] || [hay containsString:@"mint"]) {
        return @"5g|T-Mobile|310|260|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"at&t"] || [hay containsString:@"att"] || [hay containsString:@"cingular"] ||
        [hay containsString:@"cricket"]) {
        return @"5g|AT&T|310|410|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"verizon"] || [hay containsString:@"vzw"] || [hay containsString:@"visible"] ||
        [hay containsString:@"spectrum mobile"] || [hay containsString:@"xfinity mobile"]) {
        return @"5g|Verizon|311|480|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"us cellular"] || [hay containsString:@"u.s. cellular"]) {
        return @"5g|U.S. Cellular|311|580|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"dish"] || [hay containsString:@"boost"]) {
        return @"5g|Boost Mobile|313|340|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"viettel"]) {
        return @"5g|Viettel|452|04|vn|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"vnpt"] || [hay containsString:@"vinaphone"]) {
        return @"5g|Vinaphone|452|02|vn|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"mobifone"]) {
        return @"5g|MobiFone|452|01|vn|CTRadioAccessTechnologyNR";
    }
    if ([[cc uppercaseString] isEqualToString:@"VN"]) {
        return @"5g|Viettel|452|04|vn|CTRadioAccessTechnologyNR";
    }
    return @"5g|T-Mobile|310|260|us|CTRadioAccessTechnologyNR";
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor systemBackgroundColor];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 60, vc.view.bounds.size.width - 40, 36)];
    title.text = @"SuperNet — Network & Carrier";
    title.font = [UIFont boldSystemFontOfSize:22];
    title.textAlignment = NSTextAlignmentCenter;
    [vc.view addSubview:title];

    self.modeLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 108, vc.view.bounds.size.width - 40, 44)];
    self.modeLabel.numberOfLines = 2;
    self.modeLabel.textAlignment = NSTextAlignmentCenter;
    self.modeLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightSemibold];
    [vc.view addSubview:self.modeLabel];

    self.seg = [[UISegmentedControl alloc] initWithItems:@[@"Off", @"5G (T-Mobile)", @"Wi-Fi"]];
    self.seg.frame = CGRectMake(20, 162, vc.view.bounds.size.width - 40, 40);
    [self.seg addTarget:self action:@selector(onSegChanged:) forControlEvents:UIControlEventValueChanged];
    [vc.view addSubview:self.seg];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(20, 218, vc.view.bounds.size.width - 40, 48);
    btn.backgroundColor = [UIColor systemBlueColor];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.layer.cornerRadius = 10;
    [btn setTitle:@"Check IP & Auto-Set (5G+Carrier / Wi-Fi)" forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(checkIPAndAutoSet) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:btn];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 280, vc.view.bounds.size.width - 40, 280)];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.statusLabel.text = @"Tap 'Check IP & Auto-Set' to detect IP & carrier.";
    [vc.view addSubview:self.statusLabel];

    self.window.rootViewController = vc;
    [self.window makeKeyAndVisible];
    [self refreshModeUI];
    return YES;
}

- (void)writeCfg:(NSString *)cfg {
    [AppDelegate applyNetConfig:cfg];
    [self refreshModeUI];
}

- (void)refreshModeUI {
    NSString *cur = [AppDelegate readActiveConfig];
    if (!cur.length) cur = @"off";
    self.modeLabel.text = [NSString stringWithFormat:@"Active: %@", cur];
    NSString *low = [cur lowercaseString];
    if ([low hasPrefix:@"5g"]) self.seg.selectedSegmentIndex = 1;
    else if ([low hasPrefix:@"wifi"]) self.seg.selectedSegmentIndex = 2;
    else self.seg.selectedSegmentIndex = 0;
}

- (void)onSegChanged:(UISegmentedControl *)sender {
    if (sender.selectedSegmentIndex == 1) [self writeCfg:@"5g|T-Mobile|310|260|us|CTRadioAccessTechnologyNR"];
    else if (sender.selectedSegmentIndex == 2) [self writeCfg:@"wifi"];
    else [self writeCfg:@"off"];
}

- (void)checkIPAndAutoSet {
    self.statusLabel.text = @"Checking IP via system network/proxy...";
    NSDictionary *proxyDict = CFBridgingRelease(CFNetworkCopySystemProxySettings()) ?: @{};
    NSString *pxInfo = @"none";
    if ([proxyDict[@"HTTPEnable"] intValue] == 1 && proxyDict[@"HTTPProxy"]) {
        pxInfo = [NSString stringWithFormat:@"HTTP %@:%@", proxyDict[@"HTTPProxy"], proxyDict[@"HTTPPort"] ?: @""];
    } else if ([proxyDict[@"HTTPSEnable"] intValue] == 1 && proxyDict[@"HTTPSProxy"]) {
        pxInfo = [NSString stringWithFormat:@"HTTPS %@:%@", proxyDict[@"HTTPSProxy"], proxyDict[@"HTTPSPort"] ?: @""];
    } else if ([proxyDict[@"SOCKSEnable"] intValue] == 1 && proxyDict[@"SOCKSProxy"]) {
        pxInfo = [NSString stringWithFormat:@"SOCKS %@:%@", proxyDict[@"SOCKSProxy"], proxyDict[@"SOCKSPort"] ?: @""];
    }

    // Use defaultSessionConfiguration with cache disabled so iOS automatically attaches
    // saved Wi-Fi proxy Keychain credentials (username/password) on 407 challenges.
    NSURLSessionConfiguration *scfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    scfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    scfg.URLCache = nil;
    scfg.timeoutIntervalForRequest = 15;
    NSURLSession *sess = [NSURLSession sessionWithConfiguration:scfg];

    NSURL *url = [NSURL URLWithString:@"http://ip-api.com/json/?fields=status,query,countryCode,isp,org,as,mobile,proxy,hosting"];
    [[sess dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [sess finishTasksAndInvalidate];
        if (!err && data) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([j isKindOfClass:[NSDictionary class]] && [j[@"status"] isEqual:@"success"]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    BOOL isMobile = [j[@"mobile"] boolValue];
                    NSString *cfg = isMobile
                        ? [AppDelegate carrierConfigForISP:j[@"isp"] org:j[@"org"] cc:j[@"countryCode"]]
                        : @"wifi";
                    [self writeCfg:cfg];
                    self.statusLabel.text = [NSString stringWithFormat:
                        @"Proxy: %@\nIP: %@ (%@)\nISP: %@\nOrg: %@\nAS: %@\nMobile: %@\nApplied: %@",
                        pxInfo,
                        j[@"query"] ?: @"-",
                        j[@"countryCode"] ?: @"-",
                        j[@"isp"] ?: @"-",
                        j[@"org"] ?: @"-",
                        j[@"as"] ?: @"-",
                        isMobile ? @"YES (Carrier)" : @"NO (Residential/PC)",
                        cfg];
                });
                return;
            }
        }
        // Fallback over HTTPS (ipwho.is) in case the HTTP proxy only permits HTTPS CONNECT (port 443)
        NSURLSessionConfiguration *scfg2 = [NSURLSessionConfiguration defaultSessionConfiguration];
        scfg2.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        scfg2.URLCache = nil;
        scfg2.timeoutIntervalForRequest = 15;
        NSURLSession *sess2 = [NSURLSession sessionWithConfiguration:scfg2];
        NSURL *url2 = [NSURL URLWithString:@"https://ipwho.is/"];
        [[sess2 dataTaskWithURL:url2 completionHandler:^(NSData *d2, NSURLResponse *r2, NSError *e2) {
            [sess2 finishTasksAndInvalidate];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (e2 || !d2) {
                    self.statusLabel.text = [NSString stringWithFormat:@"Proxy: %@\nError: %@",
                                             pxInfo, (e2 ?: err).localizedDescription ?: @"no data"];
                    return;
                }
                NSDictionary *j2 = [NSJSONSerialization JSONObjectWithData:d2 options:0 error:nil];
                if (![j2 isKindOfClass:[NSDictionary class]] || ([j2[@"success"] respondsToSelector:@selector(boolValue)] && ![j2[@"success"] boolValue])) {
                    self.statusLabel.text = [NSString stringWithFormat:@"Proxy: %@\nInvalid response", pxInfo];
                    return;
                }
                NSDictionary *conn = [j2[@"connection"] isKindOfClass:[NSDictionary class]] ? j2[@"connection"] : @{};
                NSString *isp = conn[@"isp"] ?: @"";
                NSString *org = conn[@"org"] ?: @"";
                NSString *cc = j2[@"country_code"] ?: @"US";
                NSString *low = [[NSString stringWithFormat:@"%@ %@", isp, org] lowercaseString];
                BOOL isMobile = ([low containsString:@"t-mobile"] || [low containsString:@"verizon"] ||
                                 [low containsString:@"at&t"] || [low containsString:@"wireless"] ||
                                 [low containsString:@"cellular"] || [low containsString:@"mobile"] ||
                                 [low containsString:@"viettel"] || [low containsString:@"vinaphone"] ||
                                 [low containsString:@"mobifone"]);
                NSString *cfg = isMobile ? [AppDelegate carrierConfigForISP:isp org:org cc:cc] : @"wifi";
                [self writeCfg:cfg];
                self.statusLabel.text = [NSString stringWithFormat:
                    @"Proxy: %@\nIP: %@ (%@)\nISP: %@\nOrg: %@\nMobile: %@\nApplied: %@",
                    pxInfo,
                    j2[@"ip"] ?: @"-",
                    cc,
                    isp,
                    org,
                    isMobile ? @"YES (Carrier)" : @"NO (Residential/PC)",
                    cfg];
            });
        }] resume];
    }] resume];
}

+ (int)runAutoDetectCLI {
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block int rc = 1;
    NSURLSessionConfiguration *scfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    scfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    scfg.URLCache = nil;
    scfg.timeoutIntervalForRequest = 15;
    NSURLSession *sess = [NSURLSession sessionWithConfiguration:scfg];
    NSURL *url = [NSURL URLWithString:@"http://ip-api.com/json/?fields=status,query,countryCode,isp,org,as,mobile,proxy,hosting"];
    [[sess dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [sess finishTasksAndInvalidate];
        if (!err && data) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([j isKindOfClass:[NSDictionary class]] && [j[@"status"] isEqual:@"success"]) {
                BOOL isMobile = [j[@"mobile"] boolValue];
                NSString *cfg = isMobile
                    ? [AppDelegate carrierConfigForISP:j[@"isp"] org:j[@"org"] cc:j[@"countryCode"]]
                    : @"wifi";
                [AppDelegate applyNetConfig:cfg];
                printf("IP=%s CC=%s ISP=%s Mobile=%d -> Applied=%s\n",
                       [j[@"query"] ?: @"-" UTF8String],
                       [j[@"countryCode"] ?: @"-" UTF8String],
                       [j[@"isp"] ?: @"-" UTF8String],
                       isMobile ? 1 : 0,
                       cfg.UTF8String);
                rc = 0;
            }
        }
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)));
    return rc;
}

@end
