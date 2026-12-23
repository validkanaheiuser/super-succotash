#import <UIKit/UIKit.h>
#import <sys/stat.h>
#import <unistd.h>
#import <string.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
+ (void)applyNetMode:(NSString *)mode;
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc >= 3 && strcmp(argv[1], "--set") == 0) {
            const char *m = argv[2];
            NSString *ms = (strcmp(m, "5g") == 0 || strcmp(m, "cellular") == 0) ? @"5g" :
                           (strcmp(m, "wifi") == 0 ? @"wifi" : @"off");
            [AppDelegate applyNetMode:ms];
            printf("SuperNet mode set to %s\n", ms.UTF8String);
            return 0;
        }
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
