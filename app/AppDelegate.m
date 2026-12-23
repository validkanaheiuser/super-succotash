#import <UIKit/UIKit.h>
#import <sys/stat.h>
#import <notify.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) UILabel *statusLabel;
@property (strong, nonatomic) UILabel *modeLabel;
@property (strong, nonatomic) UISegmentedControl *seg;
@end

@implementation AppDelegate

static NSString *const kModePath = @"/var/tmp/wmnet_mode.txt";

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor systemBackgroundColor];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 60, vc.view.bounds.size.width - 40, 36)];
    title.text = @"SuperNet — Network Spoofer";
    title.font = [UIFont boldSystemFontOfSize:22];
    title.textAlignment = NSTextAlignmentCenter;
    [vc.view addSubview:title];

    self.modeLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 110, vc.view.bounds.size.width - 40, 32)];
    self.modeLabel.textAlignment = NSTextAlignmentCenter;
    self.modeLabel.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightSemibold];
    [vc.view addSubview:self.modeLabel];

    self.seg = [[UISegmentedControl alloc] initWithItems:@[@"Off", @"5G", @"Wi-Fi"]];
    self.seg.frame = CGRectMake(20, 156, vc.view.bounds.size.width - 40, 40);
    [self.seg addTarget:self action:@selector(onSegChanged:) forControlEvents:UIControlEventValueChanged];
    [vc.view addSubview:self.seg];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(20, 214, vc.view.bounds.size.width - 40, 48);
    btn.backgroundColor = [UIColor systemBlueColor];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.layer.cornerRadius = 10;
    [btn setTitle:@"Check IP & Auto-Set (5G / Wi-Fi)" forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(checkIPAndAutoSet) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:btn];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 280, vc.view.bounds.size.width - 40, 240)];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.statusLabel.text = @"Tap 'Check IP & Auto-Set' to detect IP type.";
    [vc.view addSubview:self.statusLabel];

    self.window.rootViewController = vc;
    [self.window makeKeyAndVisible];
    [self refreshModeUI];
    return YES;
}

+ (void)applyNetMode:(NSString *)mode {
    [mode writeToFile:kModePath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    chmod(kModePath.UTF8String, 0666);

    BOOL wrote = NO;
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls) {
            id ws = [wsCls performSelector:@selector(defaultWorkspace)];
            NSArray *apps = [ws performSelector:@selector(allInstalledApplications)];
            for (id app in apps) {
                NSString *bid = [app performSelector:@selector(applicationIdentifier)];
                if ([bid isEqualToString:@"com.walmart.electronics"]) {
                    NSURL *dataURL = [app performSelector:@selector(dataContainerURL)];
                    if (dataURL.path.length) {
                        NSString *wmTmp = [[dataURL.path stringByAppendingPathComponent:@"tmp"] stringByAppendingPathComponent:@"wmnet_mode.txt"];
                        wrote = [mode writeToFile:wmTmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
                        chmod(wmTmp.UTF8String, 0666);
                        chown(wmTmp.UTF8String, 501, 501);
                    }
                    break;
                }
            }
        }
    } @catch (NSException *e) {}

    if (!wrote) {
        NSString *appsDir = @"/var/mobile/Containers/Data/Application";
        NSArray *uuids = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:appsDir error:nil];
        NSData *needle = [@"com.walmart.electronics" dataUsingEncoding:NSUTF8StringEncoding];
        for (NSString *u in uuids) {
            NSString *metaPath = [[appsDir stringByAppendingPathComponent:u] stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
            NSData *md = [NSData dataWithContentsOfFile:metaPath];
            if (md && [md rangeOfData:needle options:0 range:NSMakeRange(0, md.length)].location != NSNotFound) {
                NSString *wmTmp = [[[appsDir stringByAppendingPathComponent:u] stringByAppendingPathComponent:@"tmp"] stringByAppendingPathComponent:@"wmnet_mode.txt"];
                [mode writeToFile:wmTmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
                chmod(wmTmp.UTF8String, 0666);
                chown(wmTmp.UTF8String, 501, 501);
            }
        }
    }
}

- (void)writeMode:(NSString *)mode {
    [AppDelegate applyNetMode:mode];
    [self refreshModeUI];
}

- (void)refreshModeUI {
    NSString *cur = [NSString stringWithContentsOfFile:kModePath encoding:NSUTF8StringEncoding error:nil];
    cur = [[cur stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if (!cur.length) cur = @"off";
    self.modeLabel.text = [NSString stringWithFormat:@"Active Mode: %@", [cur uppercaseString]];
    if ([cur isEqualToString:@"5g"]) self.seg.selectedSegmentIndex = 1;
    else if ([cur isEqualToString:@"wifi"]) self.seg.selectedSegmentIndex = 2;
    else self.seg.selectedSegmentIndex = 0;
}

- (void)onSegChanged:(UISegmentedControl *)sender {
    if (sender.selectedSegmentIndex == 1) [self writeMode:@"5g"];
    else if (sender.selectedSegmentIndex == 2) [self writeMode:@"wifi"];
    else [self writeMode:@"off"];
}

- (void)checkIPAndAutoSet {
    self.statusLabel.text = @"Checking IP...";
    NSURL *url = [NSURL URLWithString:@"http://ip-api.com/json/?fields=status,query,isp,org,as,mobile,proxy,hosting"];
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                self.statusLabel.text = [NSString stringWithFormat:@"Error: %@", err.localizedDescription ?: @"no data"];
                return;
            }
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![j isKindOfClass:[NSDictionary class]]) {
                self.statusLabel.text = @"Invalid JSON response";
                return;
            }
            BOOL isMobile = [j[@"mobile"] boolValue];
            NSString *mode = isMobile ? @"5g" : @"wifi";
            [self writeMode:mode];
            self.statusLabel.text = [NSString stringWithFormat:
                @"IP: %@\nISP: %@\nOrg: %@\nAS: %@\nMobile: %@\nAuto Applied: %@",
                j[@"query"] ?: @"-",
                j[@"isp"] ?: @"-",
                j[@"org"] ?: @"-",
                j[@"as"] ?: @"-",
                isMobile ? @"YES (Carrier)" : @"NO (Residential/PC)",
                [mode uppercaseString]];
        });
    }] resume];
}

@end
