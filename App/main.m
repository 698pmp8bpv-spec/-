// AppVault — مكتبة تطبيقات App Store (UIKit أصلي، يدعم iOS 12+)
#import <UIKit/UIKit.h>

#pragma mark - Helpers

static UIColor *AVAccent(void) { return [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1]; }
static UIColor *AVGreen(void)  { return [UIColor colorWithRed:0.20 green:0.70 blue:0.35 alpha:1]; }
static UIColor *AVOrange(void) { return [UIColor colorWithRed:0.95 green:0.55 blue:0.10 alpha:1]; }
static UIColor *AVSecondaryText(void) { return [UIColor colorWithWhite:0.45 alpha:1]; }

static NSString *AVStr(id v) {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return @"";
}

static NSString *AVTargetiOS(void) {
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:@"targetiOS"];
    return v.length ? v : [UIDevice currentDevice].systemVersion;
}

static NSString *AVCountry(void) {
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:@"country"];
    if (v.length) return v;
    NSString *cc = [[NSLocale currentLocale] objectForKey:NSLocaleCountryCode];
    return cc.length ? cc.lowercaseString : @"us";
}

// هل النسخة الحالية للتطبيق تشتغل على نسخة iOS المستهدفة؟
static BOOL AVCompatible(NSString *minOS, NSString *target) {
    if (!minOS.length) return YES;
    return [minOS compare:target options:NSNumericSearch] != NSOrderedDescending;
}

static NSString *AVSize(id bytes) {
    long long b = [AVStr(bytes) longLongValue];
    if (b <= 0) return @"—";
    return [NSByteCountFormatter stringFromByteCount:b countStyle:NSByteCountFormatterCountStyleFile];
}

static void AVToast(UIViewController *vc, NSString *msg) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:msg preferredStyle:UIAlertControllerStyleAlert];
    [vc presentViewController:a animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [a dismissViewControllerAnimated:YES completion:nil];
    });
}

static void AVCopy(UIViewController *vc, NSString *text) {
    if (!text.length) return;
    [UIPasteboard generalPasteboard].string = text;
    AVToast(vc, [NSString stringWithFormat:@"تم النسخ:\n%@", text]);
}

#pragma mark - Store (المكتبة المحفوظة)

@interface AVStore : NSObject
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *apps;
+ (instancetype)shared;
- (NSMutableDictionary *)appWithId:(NSString *)trackId;
- (NSMutableDictionary *)saveApp:(NSDictionary *)info;
- (void)removeAppWithId:(NSString *)trackId;
- (void)save;
@end

@implementation AVStore
+ (instancetype)shared {
    static AVStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [AVStore new]; [s load]; });
    return s;
}
- (NSString *)path {
    NSString *doc = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [doc stringByAppendingPathComponent:@"library.json"];
}
- (void)load {
    self.apps = [NSMutableArray array];
    NSData *d = [NSData dataWithContentsOfFile:[self path]];
    if (!d) return;
    id arr = [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil];
    if ([arr isKindOfClass:[NSArray class]]) {
        for (id x in arr) if ([x isKindOfClass:[NSMutableDictionary class]]) [self.apps addObject:x];
    }
}
- (void)save {
    NSData *d = [NSJSONSerialization dataWithJSONObject:self.apps options:NSJSONWritingPrettyPrinted error:nil];
    [d writeToFile:[self path] atomically:YES];
}
- (NSMutableDictionary *)appWithId:(NSString *)trackId {
    for (NSMutableDictionary *a in self.apps) if ([AVStr(a[@"trackId"]) isEqualToString:trackId]) return a;
    return nil;
}
- (NSMutableDictionary *)saveApp:(NSDictionary *)info {
    NSString *tid = AVStr(info[@"trackId"]);
    NSMutableDictionary *existing = [self appWithId:tid];
    NSArray *keys = @[@"trackId", @"trackName", @"artistName", @"artworkUrl100", @"artworkUrl512",
                      @"version", @"minimumOsVersion", @"bundleId", @"formattedPrice", @"fileSizeBytes",
                      @"primaryGenreName", @"trackViewUrl"];
    NSMutableDictionary *m = existing ?: [NSMutableDictionary dictionary];
    for (NSString *k in keys) if (info[k]) m[k] = AVStr(info[k]);
    if (!m[@"codes"]) m[@"codes"] = [NSMutableArray array];
    if (!existing) [self.apps insertObject:m atIndex:0];
    [self save];
    return m;
}
- (void)removeAppWithId:(NSString *)trackId {
    NSMutableDictionary *a = [self appWithId:trackId];
    if (a) { [self.apps removeObject:a]; [self save]; }
}
@end

#pragma mark - Image loader (تحميل الأيقونات مع كاش)

@interface AVImages : NSObject
+ (void)load:(NSString *)url done:(void (^)(UIImage *img))done;
@end

@implementation AVImages
+ (NSCache *)cache { static NSCache *c; static dispatch_once_t o; dispatch_once(&o, ^{ c = [NSCache new]; c.countLimit = 400; }); return c; }
+ (NSString *)diskPath:(NSString *)url {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"icons"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *name = [NSString stringWithFormat:@"%lu.img", (unsigned long)url.hash];
    return [dir stringByAppendingPathComponent:name];
}
+ (void)load:(NSString *)url done:(void (^)(UIImage *))done {
    if (!url.length) { done(nil); return; }
    UIImage *mem = [[self cache] objectForKey:url];
    if (mem) { done(mem); return; }
    NSString *p = [self diskPath:url];
    UIImage *disk = [UIImage imageWithContentsOfFile:p];
    if (disk) { [[self cache] setObject:disk forKey:url]; done(disk); return; }
    NSURL *u = [NSURL URLWithString:url];
    if (!u) { done(nil); return; }
    [[[NSURLSession sharedSession] dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *img = data ? [UIImage imageWithData:data] : nil;
        if (img) { [data writeToFile:p atomically:YES]; [[self cache] setObject:img forKey:url]; }
        dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    }] resume];
}
@end

#pragma mark - App cell

@interface AVAppCell : UITableViewCell
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *name, *dev, *info, *badge;
@property (nonatomic, copy) NSString *iconURL;
- (void)configure:(NSDictionary *)app;
@end

@implementation AVAppCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        _icon = [UIImageView new];
        _icon.layer.cornerRadius = 14; _icon.layer.masksToBounds = YES;
        _icon.layer.borderWidth = 0.5; _icon.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.12].CGColor;
        _icon.backgroundColor = [UIColor colorWithWhite:0.92 alpha:1];
        _icon.translatesAutoresizingMaskIntoConstraints = NO;
        _name = [UILabel new]; _name.font = [UIFont boldSystemFontOfSize:16];
        _dev = [UILabel new]; _dev.font = [UIFont systemFontOfSize:13]; _dev.textColor = AVSecondaryText();
        _info = [UILabel new]; _info.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular]; _info.textColor = AVSecondaryText();
        _badge = [UILabel new]; _badge.font = [UIFont boldSystemFontOfSize:12];
        UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[_name, _dev, _info, _badge]];
        st.axis = UILayoutConstraintAxisVertical; st.spacing = 2;
        st.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_icon]; [self.contentView addSubview:st];
        [NSLayoutConstraint activateConstraints:@[
            [_icon.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14],
            [_icon.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_icon.widthAnchor constraintEqualToConstant:64], [_icon.heightAnchor constraintEqualToConstant:64],
            [st.leadingAnchor constraintEqualToAnchor:_icon.trailingAnchor constant:12],
            [st.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [st.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10],
            [st.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-10],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:86],
        ]];
    }
    return self;
}
- (void)configure:(NSDictionary *)app {
    self.name.text = AVStr(app[@"trackName"]);
    self.dev.text = AVStr(app[@"artistName"]);
    NSUInteger codes = [app[@"codes"] isKindOfClass:[NSArray class]] ? [app[@"codes"] count] : 0;
    NSString *codesTxt = codes ? [NSString stringWithFormat:@"  •  %lu كود", (unsigned long)codes] : @"";
    self.info.text = [NSString stringWithFormat:@"ID %@  •  v%@%@", AVStr(app[@"trackId"]), AVStr(app[@"version"]), codesTxt];
    NSString *minOS = AVStr(app[@"minimumOsVersion"]);
    NSString *target = AVTargetiOS();
    if (AVCompatible(minOS, target)) {
        self.badge.text = [NSString stringWithFormat:@"✓ النسخة الحالية تشتغل على iOS %@", target];
        self.badge.textColor = AVGreen();
    } else {
        self.badge.text = [NSString stringWithFormat:@"⚠︎ الحالية تتطلب iOS %@ — تحتاج نسخة أقدم", minOS];
        self.badge.textColor = AVOrange();
    }
    NSString *url = AVStr(app[@"artworkUrl100"]);
    self.iconURL = url; self.icon.image = nil;
    __weak typeof(self) w = self;
    [AVImages load:url done:^(UIImage *img) { if ([w.iconURL isEqualToString:url]) w.icon.image = img; }];
}
@end

#pragma mark - Detail

@interface AVDetailVC : UITableViewController
@property (nonatomic, strong) NSDictionary *app; // بيانات البحث أو المحفوظة
@end

@interface AVDetailVC ()
@property (nonatomic, strong) NSArray<NSArray *> *infoRows; // [title, value]
@property (nonatomic, strong) UIImage *bigIcon;
@end

@implementation AVDetailVC
- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }

- (NSMutableDictionary *)saved { return [[AVStore shared] appWithId:AVStr(self.app[@"trackId"])]; }
- (NSArray *)codes {
    NSArray *c = [self saved][@"codes"] ?: @[];
    return [c sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [AVStr(b[@"ios"]) compare:AVStr(a[@"ios"]) options:NSNumericSearch];
    }];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = AVStr(self.app[@"trackName"]);
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [self buildRows];
    [self buildHeader];
    [self refreshFromStore];
}

- (void)buildRows {
    NSDictionary *a = self.app;
    self.infoRows = @[
        @[@"App ID", AVStr(a[@"trackId"])],
        @[@"Bundle ID", AVStr(a[@"bundleId"])],
        @[@"الإصدار الحالي", AVStr(a[@"version"])],
        @[@"أقل iOS للإصدار الحالي", AVStr(a[@"minimumOsVersion"])],
        @[@"المطوّر", AVStr(a[@"artistName"])],
        @[@"التصنيف", AVStr(a[@"primaryGenreName"])],
        @[@"السعر", AVStr(a[@"formattedPrice"]).length ? AVStr(a[@"formattedPrice"]) : @"—"],
        @[@"الحجم", AVSize(a[@"fileSizeBytes"])],
    ];
}

- (void)buildHeader {
    CGFloat w = self.view.bounds.size.width;
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 200)];
    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake((w - 120) / 2, 18, 120, 120)];
    iv.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    iv.layer.cornerRadius = 26; iv.layer.masksToBounds = YES;
    iv.backgroundColor = [UIColor colorWithWhite:0.9 alpha:1];
    [h addSubview:iv];
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, 146, w - 32, 44)];
    l.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    l.textAlignment = NSTextAlignmentCenter; l.numberOfLines = 2;
    l.font = [UIFont boldSystemFontOfSize:18]; l.text = AVStr(self.app[@"trackName"]);
    [h addSubview:l];
    self.tableView.tableHeaderView = h;
    NSString *big = AVStr(self.app[@"artworkUrl512"]);
    if (!big.length) big = AVStr(self.app[@"artworkUrl100"]);
    __weak typeof(self) ws = self;
    [AVImages load:big done:^(UIImage *img) { iv.image = img; ws.bigIcon = img; }];
}

- (void)refreshFromStore { [self.tableView reloadData]; }

#pragma mark table
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 3; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    if (s == 0) return @"المعلومات (اضغط للنسخ)";
    if (s == 1) return @"إجراءات";
    return @"أكواد النسخ حسب iOS (EVID)";
}
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == 2) return @"أضف كود النسخة (External Version ID) اللي تلقاه في AppStore++ لكل نسخة iOS، وبيتحفظ هنا. اضغط على أي كود عشان تنسخه، واسحب لليسار عشان تحذفه.";
    return nil;
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return self.infoRows.count;
    if (s == 1) return 3;
    return [self codes].count + 1;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:15];
    if (ip.section == 0) {
        c.textLabel.text = self.infoRows[ip.row][0];
        c.detailTextLabel.text = self.infoRows[ip.row][1];
        c.detailTextLabel.adjustsFontSizeToFitWidth = YES;
        if (ip.row == 3) {
            BOOL ok = AVCompatible(self.infoRows[3][1], AVTargetiOS());
            c.detailTextLabel.textColor = ok ? AVGreen() : AVOrange();
        }
    } else if (ip.section == 1) {
        c.textLabel.textColor = AVAccent();
        if (ip.row == 0) c.textLabel.text = @"فتح في App Store";
        if (ip.row == 1) {
            BOOL isSaved = [self saved] != nil;
            c.textLabel.text = isSaved ? @"إزالة من مكتبتي" : @"حفظ في مكتبتي";
            if (isSaved) c.textLabel.textColor = [UIColor redColor];
        }
        if (ip.row == 2) c.textLabel.text = @"حفظ الأيقونة في الصور";
    } else {
        NSArray *codes = [self codes];
        if (ip.row < (NSInteger)codes.count) {
            NSDictionary *k = codes[ip.row];
            c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            NSString *ver = AVStr(k[@"appVersion"]);
            c.textLabel.text = [NSString stringWithFormat:@"iOS %@%@", AVStr(k[@"ios"]), ver.length ? [NSString stringWithFormat:@"  ←  نسخة التطبيق %@", ver] : @""];
            c.textLabel.font = [UIFont boldSystemFontOfSize:15];
            c.detailTextLabel.text = [NSString stringWithFormat:@"الكود: %@", AVStr(k[@"evid"])];
            c.detailTextLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
            c.detailTextLabel.textColor = AVAccent();
        } else {
            c.textLabel.text = @"＋ إضافة كود لنسخة iOS";
            c.textLabel.textColor = AVAccent();
        }
    }
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) { AVCopy(self, self.infoRows[ip.row][1]); return; }
    if (ip.section == 1) {
        if (ip.row == 0) {
            NSString *s = [NSString stringWithFormat:@"itms-apps://itunes.apple.com/app/id%@", AVStr(self.app[@"trackId"])];
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:s] options:@{} completionHandler:nil];
        } else if (ip.row == 1) {
            if ([self saved]) [[AVStore shared] removeAppWithId:AVStr(self.app[@"trackId"])];
            else { [[AVStore shared] saveApp:self.app]; AVToast(self, @"انحفظ في مكتبتي ✓"); }
            [tv reloadData];
        } else if (ip.row == 2) {
            if (self.bigIcon) {
                UIImageWriteToSavedPhotosAlbum(self.bigIcon, nil, nil, nil);
                AVToast(self, @"انحفظت الأيقونة في الصور ✓");
            }
        }
        return;
    }
    NSArray *codes = [self codes];
    if (ip.row < (NSInteger)codes.count) AVCopy(self, AVStr(codes[ip.row][@"evid"]));
    else [self addCode];
}

- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip {
    return ip.section == 2 && ip.row < (NSInteger)[self codes].count;
}
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)st forRowAtIndexPath:(NSIndexPath *)ip {
    if (st != UITableViewCellEditingStyleDelete) return;
    NSDictionary *k = [self codes][ip.row];
    [[self saved][@"codes"] removeObject:k];
    [[AVStore shared] save];
    [tv reloadData];
}

- (void)addCode {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"إضافة كود"
        message:@"اكتب نسخة iOS وكود النسخة (EVID) من AppStore++" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.placeholder = @"نسخة iOS، مثل 12.5.7"; t.keyboardType = UIKeyboardTypeDecimalPad; t.text = AVTargetiOS(); }];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.placeholder = @"الكود (EVID)، مثل 836593431"; t.keyboardType = UIKeyboardTypeNumberPad; }];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.placeholder = @"نسخة التطبيق (اختياري)، مثل 15.20.1"; t.keyboardType = UIKeyboardTypeDecimalPad; }];
    [a addAction:[UIAlertAction actionWithTitle:@"إلغاء" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) w = self;
    [a addAction:[UIAlertAction actionWithTitle:@"حفظ" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *ios = [a.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *evid = [a.textFields[1].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *ver = [a.textFields[2].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!ios.length || !evid.length) { AVToast(w, @"لازم تكتب نسخة iOS والكود"); return; }
        NSMutableDictionary *m = [w saved] ?: [[AVStore shared] saveApp:w.app];
        [m[@"codes"] addObject:[@{@"ios": ios, @"evid": evid, @"appVersion": ver ?: @""} mutableCopy]];
        [[AVStore shared] save];
        [w.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

#pragma mark - Search (البحث بالاسم)

@interface AVSearchVC : UITableViewController <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *bar;
@property (nonatomic, strong) NSArray *results;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) UIActivityIndicatorView *spin;
@end

@implementation AVSearchVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"بحث";
    self.results = @[];
    [self.tableView registerClass:[AVAppCell class] forCellReuseIdentifier:@"app"];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 90;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    self.bar = [UISearchBar new];
    self.bar.placeholder = @"اكتب اسم التطبيق…";
    self.bar.delegate = self;
    self.bar.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.bar sizeToFit];
    self.tableView.tableHeaderView = self.bar;

    self.status = [UILabel new];
    self.status.textAlignment = NSTextAlignmentCenter; self.status.numberOfLines = 0;
    self.status.textColor = AVSecondaryText(); self.status.font = [UIFont systemFontOfSize:15];
    self.status.text = @"ابحث عن أي تطبيق بالاسم\nوبيطلع لك الـ ID والأيقونة وأقل iOS يدعمه";
    self.tableView.backgroundView = self.status;

    self.spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.spin.hidesWhenStopped = YES;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:self.spin];
    [self updateSettingsButton];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }

- (void)updateSettingsButton {
    NSString *t = [NSString stringWithFormat:@"iOS %@ · %@", AVTargetiOS(), AVCountry().uppercaseString];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:t style:UIBarButtonItemStylePlain target:self action:@selector(settings)];
}

- (void)settings {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"الإعدادات"
        message:@"نسخة iOS اللي تبي تفحص التوافق معها، ودولة المتجر (رمز من حرفين مثل om أو us أو sa)" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.text = AVTargetiOS(); t.placeholder = @"نسخة iOS"; t.keyboardType = UIKeyboardTypeDecimalPad; }];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.text = AVCountry(); t.placeholder = @"دولة المتجر"; t.autocapitalizationType = UITextAutocapitalizationTypeNone; }];
    [a addAction:[UIAlertAction actionWithTitle:@"إلغاء" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"رجوع لنسخة جهازي" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"targetiOS"];
        [self updateSettingsButton]; [self.tableView reloadData];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"حفظ" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *ios = [a.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *cc = [a.textFields[1].text.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (ios.length) [[NSUserDefaults standardUserDefaults] setObject:ios forKey:@"targetiOS"];
        if (cc.length == 2) [[NSUserDefaults standardUserDefaults] setObject:cc forKey:@"country"];
        [self updateSettingsButton];
        if (self.bar.text.length) [self search:self.bar.text]; else [self.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)sb { [sb resignFirstResponder]; [self search:sb.text]; }
- (void)searchBar:(UISearchBar *)sb textDidChange:(NSString *)text {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(search:) object:nil];
    if (text.length >= 2) [self performSelector:@selector(search:) withObject:text afterDelay:0.6];
}

- (void)search:(NSString *)term {
    term = [term stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!term.length) return;
    [self.task cancel];
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://itunes.apple.com/search"];
    c.queryItems = @[[NSURLQueryItem queryItemWithName:@"term" value:term],
                     [NSURLQueryItem queryItemWithName:@"entity" value:@"software,iPadSoftware"],
                     [NSURLQueryItem queryItemWithName:@"country" value:AVCountry()],
                     [NSURLQueryItem queryItemWithName:@"limit" value:@"50"]];
    [self.spin startAnimating];
    __weak typeof(self) w = self;
    self.task = [[NSURLSession sharedSession] dataTaskWithURL:c.URL completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        if (e.code == NSURLErrorCancelled) return;
        NSArray *res = nil;
        if (data) {
            id j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([j isKindOfClass:[NSDictionary class]]) res = j[@"results"];
        }
        // حذف المكرر (نفس التطبيق قد يظهر للآيفون والآيباد)
        NSMutableArray *uniq = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
        for (NSDictionary *x in res) {
            if (![x isKindOfClass:[NSDictionary class]]) continue;
            NSString *tid = AVStr(x[@"trackId"]);
            if (!tid.length || [seen containsObject:tid]) continue;
            [seen addObject:tid]; [uniq addObject:x];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [w.spin stopAnimating];
            w.results = uniq;
            if (e) w.status.text = @"تعذّر الاتصال، تأكد من الإنترنت وحاول مرة ثانية";
            else if (!uniq.count) w.status.text = @"ما لقيت نتائج، جرّب اسم ثاني أو غيّر دولة المتجر";
            w.tableView.backgroundView = uniq.count ? nil : w.status;
            [w.tableView reloadData];
        });
    }];
    [self.task resume];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return self.results.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    AVAppCell *c = [tv dequeueReusableCellWithIdentifier:@"app" forIndexPath:ip];
    NSDictionary *app = self.results[ip.row];
    NSDictionary *saved = [[AVStore shared] appWithId:AVStr(app[@"trackId"])];
    NSMutableDictionary *show = [app mutableCopy];
    if (saved[@"codes"]) show[@"codes"] = saved[@"codes"];
    [c configure:show];
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    AVDetailVC *d = [AVDetailVC new]; d.app = self.results[ip.row];
    [self.navigationController pushViewController:d animated:YES];
}
@end

#pragma mark - Library (مكتبتي)

@interface AVLibraryVC : UITableViewController <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *bar;
@property (nonatomic, strong) NSArray *shown;
@property (nonatomic, strong) UILabel *empty;
@end

@implementation AVLibraryVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"مكتبتي";
    [self.tableView registerClass:[AVAppCell class] forCellReuseIdentifier:@"app"];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 90;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.bar = [UISearchBar new]; self.bar.placeholder = @"ابحث في مكتبتك بالاسم أو الـ ID";
    self.bar.delegate = self; [self.bar sizeToFit];
    self.tableView.tableHeaderView = self.bar;
    self.empty = [UILabel new]; self.empty.numberOfLines = 0; self.empty.textAlignment = NSTextAlignmentCenter;
    self.empty.textColor = AVSecondaryText();
    self.empty.text = @"مكتبتك فاضية\nاحفظ التطبيقات من تبويب البحث";
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self filter]; }
- (void)searchBar:(UISearchBar *)sb textDidChange:(NSString *)t { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)sb { [sb resignFirstResponder]; }
- (void)filter {
    NSString *q = self.bar.text;
    NSArray *all = [AVStore shared].apps;
    if (!q.length) self.shown = [all copy];
    else {
        NSPredicate *p = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *a, id b) {
            return [AVStr(a[@"trackName"]) rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound
                || [AVStr(a[@"trackId"]) containsString:q]
                || [AVStr(a[@"artistName"]) rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound;
        }];
        self.shown = [all filteredArrayUsingPredicate:p];
    }
    self.tableView.backgroundView = self.shown.count ? nil : self.empty;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return self.shown.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    AVAppCell *c = [tv dequeueReusableCellWithIdentifier:@"app" forIndexPath:ip];
    [c configure:self.shown[ip.row]];
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    AVDetailVC *d = [AVDetailVC new]; d.app = self.shown[ip.row];
    [self.navigationController pushViewController:d animated:YES];
}
- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)st forRowAtIndexPath:(NSIndexPath *)ip {
    if (st == UITableViewCellEditingStyleDelete) {
        [[AVStore shared] removeAppWithId:AVStr(self.shown[ip.row][@"trackId"])];
        [self filter];
    }
}
@end

#pragma mark - App delegate

// أيقونات التبويبات مرسومة بالكود (بدون SF Symbols عشان iOS 12)
static UIImage *AVTabIcon(int kind) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(26, 26), NO, 0);
    [[UIColor blackColor] setStroke];
    if (kind == 0) {
        UIBezierPath *c = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 3, 15, 15)]; c.lineWidth = 2.4; [c stroke];
        UIBezierPath *h = [UIBezierPath bezierPath]; [h moveToPoint:CGPointMake(16, 16)]; [h addLineToPoint:CGPointMake(23, 23)];
        h.lineWidth = 3; h.lineCapStyle = kCGLineCapRound; [h stroke];
    } else {
        for (int i = 0; i < 3; i++) {
            UIBezierPath *r = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3 + i * 7.2, 4, 5.5, 18) cornerRadius:1.5];
            r.lineWidth = 2; [r stroke];
        }
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface AVAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AVAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    [UIView appearance].semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.tintColor = AVAccent();

    UINavigationController *n1 = [[UINavigationController alloc] initWithRootViewController:[AVSearchVC new]];
    n1.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"بحث" image:AVTabIcon(0) tag:0];
    UINavigationController *n2 = [[UINavigationController alloc] initWithRootViewController:[AVLibraryVC new]];
    n2.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"مكتبتي" image:AVTabIcon(1) tag:1];
    for (UINavigationController *n in @[n1, n2]) n.navigationBar.prefersLargeTitles = YES;

    UITabBarController *tabs = [UITabBarController new];
    tabs.viewControllers = @[n1, n2];
    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AVAppDelegate class]));
    }
}
