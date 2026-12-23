#import <UIKit/UIKit.h>
#import <sys/stat.h>
#import <notify.h>
#import <string.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc >= 3 && strcmp(argv[1], "--set") == 0) {
            const char *m = argv[2];
            uint64_t st = (strcmp(m, "5g") == 0 || strcmp(m, "cellular") == 0) ? 1 :
                          (strcmp(m, "wifi") == 0 ? 2 : 0);
            int tok = -1;
            if (notify_register_check("com.wallmark.supernet.mode", &tok) == NOTIFY_STATUS_OK && tok >= 0) {
                notify_set_state(tok, st);
                notify_post("com.wallmark.supernet.mode");
                notify_cancel(tok);
            }
            NSString *ms = (st == 1) ? @"5g" : (st == 2 ? @"wifi" : @"off");
            [ms writeToFile:@"/var/tmp/wmnet_mode.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
            chmod("/var/tmp/wmnet_mode.txt", 0644);
            printf("SuperNet mode set to %s (state=%llu)\n", ms.UTF8String, st);
            return 0;
        }
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
