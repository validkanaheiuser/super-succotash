#import <UIKit/UIKit.h>
#import <string.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
+ (void)applyNetConfig:(NSString *)cfgLine;
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc >= 3 && strcmp(argv[1], "--set") == 0) {
            const char *m = argv[2];
            NSString *cfg = (strcmp(m, "5g") == 0 || strcmp(m, "cellular") == 0)
                ? @"5g|T-Mobile|310|260|us|CTRadioAccessTechnologyNR"
                : (strcmp(m, "wifi") == 0 ? @"wifi" : @"off");
            [AppDelegate applyNetConfig:cfg];
            printf("SuperNet config set to %s\n", cfg.UTF8String);
            return 0;
        }
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
