#import <UIKit/UIKit.h>
#import <CFNetwork/CFNetwork.h>
#import <sys/stat.h>
#import <unistd.h>
#import <dirent.h>
#import <fcntl.h>
#import <string.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) UILabel *statusLabel;
@property (strong, nonatomic) UILabel *modeLabel;
@property (strong, nonatomic) UISegmentedControl *seg;
+ (void)applyNetConfig:(NSString *)cfgLine;
@end

@implementation AppDelegate

static NSString *const kModePath = @"/var/tmp/wmnet_mode.txt";

+ (void)applyNetConfig:(NSString *)cfgLine {
    const char *cstr = cfgLine.UTF8String ?: "off";
    size_t clen = strlen(cstr);

    int fd0 = open(kModePath.UTF8String, O_WRONLY | O_CREAT | O_TRUNC, 0666);
    if (fd0 >= 0) {
        write(fd0, cstr, clen);
        close(fd0);
        chmod(kModePath.UTF8String, 0666);
    }

    const char *appsRoot = "/private/var/mobile/Containers/Data/Application";
    DIR *d = opendir(appsRoot);
    if (!d) return;
    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] == '.') continue;
        char metaPath[512];
        snprintf(metaPath, sizeof(metaPath), "%s/%s/.com.apple.mobile_container_manager.metadata.plist", appsRoot, ent->d_name);
        int mfd = open(metaPath, O_RDONLY);
        if (mfd < 0) continue;
        char buf[4096];
        ssize_t n = read(mfd, buf, sizeof(buf) - 1);
        close(mfd);
        if (n > 0) {
            buf[n] = '\0';
            if (memmem(buf, (size_t)n, "com.walmart.electronics", 23) != NULL) {
                char outPath[512];
                snprintf(outPath, sizeof(outPath), "%s/%s/tmp/wmnet_mode.txt", appsRoot, ent->d_name);
                int ofd = open(outPath, O_WRONLY | O_CREAT | O_TRUNC, 0666);
                if (ofd >= 0) {
                    write(ofd, cstr, clen);
                    close(ofd);
                    chmod(outPath, 0666);
                    chown(outPath, 501, 501);
                }
            }
        }
    }
    closedir(d);
}

+ (NSString *)carrierConfigForISP:(NSString *)isp org:(NSString *)org cc:(NSString *)cc {
    NSString *hay = [[NSString stringWithFormat:@"%@ %@", isp ?: @"", org ?: @""] lowercaseString];
    if ([hay containsString:@"t-mobile"] || [hay containsString:@"tmobile"] || [hay containsString:@"sprint"]) {
        return @"5g|T-Mobile|310|260|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"at&t"] || [hay containsString:@"att"] || [hay containsString:@"cingular"]) {
        return @"5g|AT&T|310|410|us|CTRadioAccessTechnologyNR";
    }
    if ([hay containsString:@"verizon"] || [hay containsString:@"vzw"]) {
        return @"5g|Verizon|311|480|us|CTRadioAccessTechnologyNR";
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

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 280, vc.view.bounds.size.width - 40, 260)];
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
    NSString *cur = [NSString stringWithContentsOfFile:kModePath encoding:NSUTF8StringEncoding error:nil];
    cur = [cur stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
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
    self.statusLabel.text = @"Checking IP via system proxy...";
    NSDictionary *proxyDict = CFBridgingRelease(CFNetworkCopySystemProxySettings()) ?: @{};
    NSString *pxInfo = @"none";
    if ([proxyDict[@"HTTPEnable"] intValue] == 1 && proxyDict[@"HTTPProxy"]) {
        pxInfo = [NSString stringWithFormat:@"HTTP %@:%@", proxyDict[@"HTTPProxy"], proxyDict[@"HTTPPort"] ?: @""];
    } else if ([proxyDict[@"HTTPSEnable"] intValue] == 1 && proxyDict[@"HTTPSProxy"]) {
        pxInfo = [NSString stringWithFormat:@"HTTPS %@:%@", proxyDict[@"HTTPSProxy"], proxyDict[@"HTTPSPort"] ?: @""];
    } else if ([proxyDict[@"SOCKSEnable"] intValue] == 1 && proxyDict[@"SOCKSProxy"]) {
        pxInfo = [NSString stringWithFormat:@"SOCKS %@:%@", proxyDict[@"SOCKSProxy"], proxyDict[@"SOCKSPort"] ?: @""];
    }

    NSURLSessionConfiguration *scfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    scfg.connectionProxyDictionary = proxyDict;
    scfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    scfg.timeoutIntervalForRequest = 15;
    NSURLSession *sess = [NSURLSession sessionWithConfiguration:scfg];

    NSURL *url = [NSURL URLWithString:@"http://ip-api.com/json/?fields=status,query,countryCode,isp,org,as,mobile,proxy,hosting"];
    [[sess dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [sess finishTasksAndInvalidate];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                self.statusLabel.text = [NSString stringWithFormat:@"Proxy: %@\nError: %@", pxInfo, err.localizedDescription ?: @"no data"];
                return;
            }
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![j isKindOfClass:[NSDictionary class]]) {
                self.statusLabel.text = [NSString stringWithFormat:@"Proxy: %@\nInvalid JSON response", pxInfo];
                return;
            }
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
    }] resume];
}

@end
