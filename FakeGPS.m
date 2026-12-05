// FakeGPS – bản độc lập (không cần CydiaSubstrate), mở bằng nút nổi kéo thả được.
// Dùng method swizzling của Objective-C runtime nên inject được bằng TrollFools.
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <MapKit/MapKit.h>
#import <objc/runtime.h>

#pragma mark - Chuỗi giao diện (sửa tại đây)

#define S_PICK_TITLE    @"Chọn vị trí"
#define S_SEARCH_HINT   @"Vui lòng nhập địa chỉ"
#define S_CLOSE_MAP     @"Đóng bản đồ"
#define S_CONFIRM       @"Xác nhận vị trí"
#define S_CONFIRM_MSG   @"Bạn đã chọn vị trí mới\nHãy bật công tắc ở góc trên bên trái để có hiệu lực!"
#define S_CANCEL        @"Hủy"
#define S_OK            @"Đồng ý"
#define S_ENABLED       @"Đã bật định vị giả"
#define S_DISABLED      @"Đã tắt định vị giả"
#define S_STATUS        @"Trạng thái"
#define S_GOT_IT        @"Đã hiểu"
#define S_NEED_PICK     @"Hãy chọn vị trí trên bản đồ trước (nhấn giữ để ghim)."

#define S_INTRO_TITLE   @"Giới thiệu FakeGPS"
#define S_VERSION       @"Phiên bản 1.2"

#define FGPS_IDLE_ALPHA 0.3   // độ mờ của nút nổi khi không dùng
#define FGPS_IDLE_DELAY 3.0   // sau bao nhiêu giây thì nút mờ đi

#pragma mark - Cấu hình / trạng thái

static NSString *const kEnabled  = @"LocationSpoofingEnabled";
static NSString *const kLat      = @"latitude";
static NSString *const kLon      = @"longitude";
static NSString *const kBtnRight = @"FGPSButtonRight";
static NSString *const kBtnY     = @"FGPSButtonY";
static NSString *const kIntroSeen = @"FGPSIntroSeen";

static BOOL gBypass = NO;   // true khi chính tweak cần đọc toạ độ thật (vd. kết quả tìm kiếm)

static NSUserDefaults *FGPSDefaults(void) { return NSUserDefaults.standardUserDefaults; }

static BOOL FGPSHasCoord(void) {
    return [FGPSDefaults() objectForKey:kLat] != nil && [FGPSDefaults() objectForKey:kLon] != nil;
}
static BOOL FGPSEnabled(void) {
    return [FGPSDefaults() boolForKey:kEnabled] && FGPSHasCoord();
}
static CLLocationCoordinate2D FGPSCoord(void) {
    return CLLocationCoordinate2DMake([FGPSDefaults() doubleForKey:kLat],
                                      [FGPSDefaults() doubleForKey:kLon]);
}
static CLLocation *FGPSMakeLocation(void) {
    return [[CLLocation alloc] initWithCoordinate:FGPSCoord()
                                         altitude:0
                               horizontalAccuracy:5
                                 verticalAccuracy:5
                                        timestamp:[NSDate date]];
}

#pragma mark - Helper UI

@class FGPSOverlayWindow;

@interface FGPSOverlayWindow : UIWindow
@end
@implementation FGPSOverlayWindow
// Chỉ nhận chạm trên nút nổi, còn lại cho xuyên xuống app.
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    if (v == self || v == self.rootViewController.view) return nil;
    return v;
}
@end

static UIWindow *FGPSAppWindow(void) {
    UIWindow *best = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            if ([w isKindOfClass:FGPSOverlayWindow.class]) continue;
            if (w.isKeyWindow) return w;
            if (!best) best = w;
        }
    }
    if (!best) {
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if ([w isKindOfClass:FGPSOverlayWindow.class]) continue;
            if (w.isKeyWindow) return w;
            if (!best) best = w;
        }
    }
    return best;
}

static UIViewController *FGPSTopVC(void) {
    UIViewController *vc = FGPSAppWindow().rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed)
        vc = vc.presentedViewController;
    return vc;
}

#pragma mark - Màn hình giới thiệu

static NSAttributedString *FGPSIntroText(void) {
    NSArray *sections = @[
        @[@"FakeGPS là gì?",
          @"Công cụ đặt vị trí GPS giả cho app mà bạn đã chèn tweak này vào. App sẽ nhận vị trí bạn chọn trên bản đồ thay cho vị trí thật."],
        @[@"Hướng dẫn sử dụng",
          @"Bước 1: Chạm nút tròn nổi trên màn hình để mở bản đồ.\nBước 2: Nhấn giữ trên bản đồ để ghim điểm muốn giả, hoặc gõ địa chỉ vào ô tìm kiếm rồi bấm Tìm.\nBước 3: Bấm \"Xác nhận vị trí\", chọn \"Đồng ý\" để lưu.\nBước 4: Gạt công tắc ở góc trên bên trái để bật định vị giả. Gạt lại để tắt.\nBước 5: Bấm \"Đóng bản đồ\". Nếu app chưa nhận vị trí mới, hãy thoát hẳn app rồi mở lại.\n\nMuốn đổi sang vị trí khác: mở bản đồ, ghim điểm mới rồi xác nhận lại."],
        @[@"Nút nổi",
          @"Kéo để di chuyển, thả ra sẽ tự hít vào mép màn hình. Nút tự mờ đi sau vài giây không dùng, chạm hoặc kéo là sáng lại. Viền xanh lá nghĩa là định vị giả đang bật."],
        @[@"Lưu ý",
          @"• Chỉ có tác dụng trong app đã chèn tweak, mỗi app lưu vị trí riêng.\n• Không thay đổi vị trí gửi lên iCloud hay Tìm của tôi (Find My).\n• Khi app cập nhật từ App Store, tweak có thể mất và cần chèn lại.\n• Một số app có thể phát hiện vị trí giả."],
        @[@"Tác giả",
          @"Châu Phong\nSĐT / Zalo: 0833434322"],
    ];
    NSMutableAttributedString *r = [NSMutableAttributedString new];
    NSDictionary *hAttr = @{NSFontAttributeName: [UIFont boldSystemFontOfSize:17],
                            NSForegroundColorAttributeName: UIColor.labelColor};
    NSDictionary *bAttr = @{NSFontAttributeName: [UIFont systemFontOfSize:15],
                            NSForegroundColorAttributeName: UIColor.secondaryLabelColor};
    for (NSArray *sec in sections) {
        [r appendAttributedString:[[NSAttributedString alloc] initWithString:[sec[0] stringByAppendingString:@"\n"] attributes:hAttr]];
        [r appendAttributedString:[[NSAttributedString alloc] initWithString:[sec[1] stringByAppendingString:@"\n\n"] attributes:bAttr]];
    }
    return r;
}

@interface FGPSIntroViewController : UIViewController
@end

@implementation FGPSIntroViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = S_INTRO_TITLE;
    title.font = [UIFont boldSystemFontOfSize:22];
    title.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:title];

    UILabel *ver = [UILabel new];
    ver.translatesAutoresizingMaskIntoConstraints = NO;
    ver.text = S_VERSION;
    ver.font = [UIFont systemFontOfSize:13];
    ver.textColor = UIColor.tertiaryLabelColor;
    ver.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:ver];

    UITextView *tv = [UITextView new];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.backgroundColor = UIColor.clearColor;
    tv.attributedText = FGPSIntroText();
    tv.textContainerInset = UIEdgeInsetsMake(8, 12, 8, 12);
    [self.view addSubview:tv];

    UIButton *ok = [UIButton buttonWithType:UIButtonTypeSystem];
    ok.translatesAutoresizingMaskIntoConstraints = NO;
    [ok setTitle:S_GOT_IT forState:UIControlStateNormal];
    ok.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    ok.backgroundColor = UIColor.systemBlueColor;
    [ok setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    ok.layer.cornerRadius = 10;
    ok.contentEdgeInsets = UIEdgeInsetsMake(12, 16, 12, 16);
    [ok addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:ok];

    UIButton *zalo = [UIButton buttonWithType:UIButtonTypeSystem];
    zalo.translatesAutoresizingMaskIntoConstraints = NO;
    [zalo setTitle:@"Liên hệ tác giả qua Zalo" forState:UIControlStateNormal];
    zalo.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    zalo.backgroundColor = UIColor.secondarySystemFillColor;
    zalo.layer.cornerRadius = 10;
    zalo.contentEdgeInsets = UIEdgeInsetsMake(12, 16, 12, 16);
    [zalo addTarget:self action:@selector(openZalo) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:zalo];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [zalo.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [zalo.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [zalo.bottomAnchor constraintEqualToAnchor:ok.topAnchor constant:-8],
        [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [title.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [ver.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4],
        [ver.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [ver.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [tv.topAnchor constraintEqualToAnchor:ver.bottomAnchor constant:8],
        [tv.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:zalo.topAnchor constant:-8],
        [ok.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [ok.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [ok.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
    ]];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)openZalo {
    NSURL *url = [NSURL URLWithString:@"https://zalo.me/0833434322"];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}
@end

#pragma mark - Màn hình bản đồ

@interface FGPSMapViewController : UIViewController <MKMapViewDelegate, UISearchBarDelegate>
@end

@implementation FGPSMapViewController {
    MKMapView *_map;
    UISearchBar *_search;
    UILabel *_label;
    UISwitch *_switch;
    UIButton *_infoBtn;
    CLGeocoder *_geocoder;
    CLLocationCoordinate2D _pin;
    BOOL _hasPin;
}

- (UIVisualEffectView *)makeBarIn:(UIView *)parent {
    UIVisualEffectView *bar = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [parent addSubview:bar];
    return bar;
}

- (UIButton *)makeButton:(NSString *)title filled:(BOOL)filled action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    b.layer.cornerRadius = 10;
    b.contentEdgeInsets = UIEdgeInsetsMake(12, 16, 12, 16);
    if (filled) {
        b.backgroundColor = UIColor.systemBlueColor;
        [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    } else {
        b.backgroundColor = UIColor.secondarySystemFillColor;
    }
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _geocoder = [CLGeocoder new];

    // Bản đồ
    _map = [[MKMapView alloc] init];
    _map.translatesAutoresizingMaskIntoConstraints = NO;
    _map.delegate = self;
    [self.view addSubview:_map];
    [NSLayoutConstraint activateConstraints:@[
        [_map.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_map.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_map.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_map.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];
    UILongPressGestureRecognizer *lp =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)];
    lp.minimumPressDuration = 0.5;
    [_map addGestureRecognizer:lp];

    // Thanh trên: công tắc (góc trên trái) + ô tìm kiếm
    UIVisualEffectView *top = [self makeBarIn:self.view];
    _switch = [UISwitch new];
    _switch.translatesAutoresizingMaskIntoConstraints = NO;
    _switch.on = FGPSEnabled();
    [_switch addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    [top.contentView addSubview:_switch];

    _search = [UISearchBar new];
    _search.translatesAutoresizingMaskIntoConstraints = NO;
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.placeholder = S_SEARCH_HINT;
    _search.delegate = self;
    [top.contentView addSubview:_search];

    _infoBtn = [UIButton buttonWithType:UIButtonTypeInfoLight];
    _infoBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_infoBtn addTarget:self action:@selector(showIntro) forControlEvents:UIControlEventTouchUpInside];
    [top.contentView addSubview:_infoBtn];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [top.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [top.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [top.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [top.bottomAnchor constraintEqualToAnchor:safe.topAnchor constant:56],
        [_switch.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [_switch.centerYAnchor constraintEqualToAnchor:safe.topAnchor constant:28],
        [_search.leadingAnchor constraintEqualToAnchor:_switch.trailingAnchor constant:4],
        [_infoBtn.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [_infoBtn.centerYAnchor constraintEqualToAnchor:safe.topAnchor constant:28],
        [_search.trailingAnchor constraintEqualToAnchor:_infoBtn.leadingAnchor constant:-2],
        [_search.centerYAnchor constraintEqualToAnchor:safe.topAnchor constant:28],
    ]];

    // Thanh dưới: toạ độ + 2 nút
    UIVisualEffectView *bottom = [self makeBarIn:self.view];
    _label = [UILabel new];
    _label.translatesAutoresizingMaskIntoConstraints = NO;
    _label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    _label.textAlignment = NSTextAlignmentCenter;
    _label.text = S_PICK_TITLE;
    [bottom.contentView addSubview:_label];

    UIButton *close = [self makeButton:S_CLOSE_MAP filled:NO action:@selector(closeTapped)];
    UIButton *ok    = [self makeButton:S_CONFIRM  filled:YES action:@selector(confirmTapped)];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[close, ok]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 12;
    [bottom.contentView addSubview:row];

    [NSLayoutConstraint activateConstraints:@[
        [bottom.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bottom.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bottom.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_label.topAnchor constraintEqualToAnchor:bottom.topAnchor constant:12],
        [_label.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [_label.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [row.topAnchor constraintEqualToAnchor:_label.bottomAnchor constant:10],
        [row.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [row.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [row.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
    ]];

    // Hiện vị trí đã lưu (nếu có)
    if (FGPSHasCoord()) {
        CLLocationCoordinate2D c = FGPSCoord();
        [self setPin:c];
        [_map setRegion:MKCoordinateRegionMake(c, MKCoordinateSpanMake(0.01, 0.01)) animated:NO];
    }
}

- (void)showIntro {
    FGPSIntroViewController *vc = [FGPSIntroViewController new];
    vc.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:vc animated:YES completion:nil];
}

// Lần đầu mở bản đồ thì tự hiện phần giới thiệu
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (![FGPSDefaults() boolForKey:kIntroSeen]) {
        [FGPSDefaults() setBool:YES forKey:kIntroSeen];
        [self showIntro];
    }
}

- (void)setPin:(CLLocationCoordinate2D)c {
    _pin = c;
    _hasPin = YES;
    [_map removeAnnotations:_map.annotations];
    MKPointAnnotation *a = [MKPointAnnotation new];
    a.coordinate = c;
    [_map addAnnotation:a];
    _label.text = [NSString stringWithFormat:@"Vĩ độ: %.6f   Kinh độ: %.6f", c.latitude, c.longitude];
}

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:S_GOT_IT style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint p = [g locationInView:_map];
    [self setPin:[_map convertPoint:p toCoordinateFromView:_map]];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
}

- (void)switchChanged:(UISwitch *)s {
    if (s.isOn && !FGPSHasCoord()) {
        [s setOn:NO animated:YES];
        [self showAlert:S_STATUS message:S_NEED_PICK];
        return;
    }
    [FGPSDefaults() setBool:s.isOn forKey:kEnabled];
    [FGPSDefaults() synchronize];
    [self showAlert:S_STATUS message:(s.isOn ? S_ENABLED : S_DISABLED)];
}

- (void)confirmTapped {
    if (!_hasPin) { [self showAlert:S_STATUS message:S_NEED_PICK]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:S_CONFIRM
                                                                message:S_CONFIRM_MSG
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:S_CANCEL style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:S_OK style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        typeof(self) me = weakSelf; if (!me) return;
        [FGPSDefaults() setDouble:me->_pin.latitude  forKey:kLat];
        [FGPSDefaults() setDouble:me->_pin.longitude forKey:kLon];
        [FGPSDefaults() synchronize];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)closeTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

#pragma mark UISearchBarDelegate

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
    [bar resignFirstResponder];
    NSString *q = bar.text;
    if (!q.length) return;
    __weak typeof(self) weakSelf = self;
    [_geocoder geocodeAddressString:q completionHandler:^(NSArray<CLPlacemark *> *marks, NSError *err) {
        typeof(self) me = weakSelf; if (!me) return;
        if (err || !marks.firstObject) {
            NSLog(@"Geocode failed with error: %@", err);
            return;
        }
        gBypass = YES;
        CLLocationCoordinate2D c = marks.firstObject.location.coordinate;
        gBypass = NO;
        [me setPin:c];
        [me->_map setRegion:MKCoordinateRegionMake(c, MKCoordinateSpanMake(0.01, 0.01)) animated:YES];
    }];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }

@end

#pragma mark - Nút nổi kéo thả được

@interface FGPSFloatController : UIViewController
@end

@implementation FGPSFloatController {
    UIButton *_btn;
    BOOL _right;
    CGFloat _yRatio;
    BOOL _dragging;
    NSTimer *_idleTimer;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    NSUserDefaults *d = FGPSDefaults();
    _right  = [d objectForKey:kBtnRight] ? [d boolForKey:kBtnRight] : YES;
    _yRatio = [d objectForKey:kBtnY] ? [d doubleForKey:kBtnY] : 0.3;

    CGFloat size = 48;
    _btn = [UIButton buttonWithType:UIButtonTypeCustom];
    _btn.frame = CGRectMake(0, 0, size, size);
    _btn.backgroundColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.9];
    _btn.layer.cornerRadius = size / 2;
    _btn.layer.borderWidth = 2.5;
    _btn.layer.shadowColor = UIColor.blackColor.CGColor;
    _btn.layer.shadowOpacity = 0.3;
    _btn.layer.shadowRadius = 4;
    _btn.layer.shadowOffset = CGSizeMake(0, 2);
    UIImageSymbolConfiguration *cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
    [_btn setImage:[UIImage systemImageNamed:@"location.fill" withConfiguration:cfg] forState:UIControlStateNormal];
    _btn.tintColor = UIColor.whiteColor;
    [_btn addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    [_btn addTarget:self action:@selector(wake) forControlEvents:UIControlEventTouchDown];
    [_btn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [self.view addSubview:_btn];

    [self refreshState];
    [self wake];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshState)
                                               name:NSUserDefaultsDidChangeNotification object:nil];
}

// Sáng lên khi chạm/kéo, rồi tự mờ đi sau FGPS_IDLE_DELAY giây
- (void)wake {
    [_idleTimer invalidate];
    [UIView animateWithDuration:0.15 animations:^{ self->_btn.alpha = 1.0; }];
    _idleTimer = [NSTimer scheduledTimerWithTimeInterval:FGPS_IDLE_DELAY
                                                  target:self
                                                selector:@selector(dim)
                                                userInfo:nil
                                                 repeats:NO];
}

- (void)dim {
    if (_dragging) return;
    [UIView animateWithDuration:0.5 animations:^{ self->_btn.alpha = FGPS_IDLE_ALPHA; }];
}

- (void)refreshState {
    // Viền xanh lá = đang bật định vị giả, trắng = đang tắt
    _btn.layer.borderColor = (FGPSEnabled() ? UIColor.systemGreenColor : UIColor.whiteColor).CGColor;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_dragging) [self placeButton];
}

- (void)placeButton {
    CGRect b = self.view.bounds;
    UIEdgeInsets in = self.view.safeAreaInsets;
    CGFloat half = _btn.bounds.size.width / 2;
    CGFloat x = _right ? CGRectGetMaxX(b) - in.right - half - 6 : in.left + half + 6;
    CGFloat usable = b.size.height - in.top - in.bottom - 2 * half;
    CGFloat y = in.top + half + _yRatio * MAX(usable, 0);
    _btn.center = CGPointMake(x, y);
}

- (void)pan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    if (g.state == UIGestureRecognizerStateBegan) { _dragging = YES; [self wake]; }
    if (g.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [g translationInView:self.view];
        v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
        [g setTranslation:CGPointZero inView:self.view];
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        _dragging = NO;
        CGRect b = self.view.bounds;
        UIEdgeInsets in = self.view.safeAreaInsets;
        CGFloat half = v.bounds.size.width / 2;
        CGFloat usable = b.size.height - in.top - in.bottom - 2 * half;
        _right = v.center.x > CGRectGetMidX(b);
        _yRatio = usable > 0 ? MIN(1, MAX(0, (v.center.y - in.top - half) / usable)) : 0.3;
        [FGPSDefaults() setBool:_right forKey:kBtnRight];
        [FGPSDefaults() setDouble:_yRatio forKey:kBtnY];
        [UIView animateWithDuration:0.25 animations:^{ [self placeButton]; }];
        [self wake];
    }
}

- (void)tapped {
    [self wake];
    UIViewController *top = FGPSTopVC();
    if (!top || [top isKindOfClass:FGPSMapViewController.class]) return;
    FGPSMapViewController *vc = [FGPSMapViewController new];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:vc animated:YES completion:nil];
}

@end

static FGPSOverlayWindow *gOverlay;

static void FGPSInstallOverlay(void) {
    if (gOverlay) return;
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)s;
            break;
        }
    }
    FGPSOverlayWindow *w = scene ? [[FGPSOverlayWindow alloc] initWithWindowScene:scene]
                                 : [[FGPSOverlayWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    w.windowLevel = UIWindowLevelAlert + 100;
    w.backgroundColor = UIColor.clearColor;
    w.rootViewController = [FGPSFloatController new];
    w.hidden = NO;
    gOverlay = w;
}

#pragma mark - Giả lập vị trí

static NSHashTable<CLLocationManager *> *gManagers;
static NSTimer *gTimer;

static void FGPSPush(CLLocationManager *m) {
    id<CLLocationManagerDelegate> d = m.delegate;
    if (!d || !FGPSEnabled()) return;
    if ([d respondsToSelector:@selector(locationManager:didUpdateLocations:)])
        [d locationManager:m didUpdateLocations:@[FGPSMakeLocation()]];
}

static void FGPSEnsureTimer(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gTimer) return;
        gTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
            if (!FGPSEnabled()) return;
            NSArray *all;
            @synchronized (gManagers) { all = gManagers.allObjects; }
            for (CLLocationManager *m in all) FGPSPush(m);
        }];
    });
}

// ---- Các hàm gốc bị thay thế ----
static CLLocationCoordinate2D (*orig_coordinate)(id, SEL);
static CLLocation *(*orig_location)(id, SEL);
static void (*orig_start)(id, SEL);
static void (*orig_stop)(id, SEL);
static void (*orig_request)(id, SEL);

static CLLocationCoordinate2D new_coordinate(id slf, SEL cmd) {
    if (!gBypass && FGPSEnabled()) return FGPSCoord();
    return orig_coordinate(slf, cmd);
}
static CLLocation *new_location(id slf, SEL cmd) {
    if (FGPSEnabled()) return FGPSMakeLocation();
    return orig_location(slf, cmd);
}
static void new_start(id slf, SEL cmd) {
    orig_start(slf, cmd);
    @synchronized (gManagers) { [gManagers addObject:slf]; }
    FGPSEnsureTimer();
}
static void new_stop(id slf, SEL cmd) {
    orig_stop(slf, cmd);
    @synchronized (gManagers) { [gManagers removeObject:slf]; }
}
static void new_request(id slf, SEL cmd) {
    orig_request(slf, cmd);
    if (!FGPSEnabled()) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ FGPSPush(slf); });
}

static void FGPSSwizzle(Class c, SEL sel, IMP imp, IMP *orig) {
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return;
    *orig = method_setImplementation(m, imp);
}

__attribute__((constructor))
static void FGPSInit(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    // Bỏ qua SpringBoard và app extension
    if (!bid || [bid isEqualToString:@"com.apple.springboard"] ||
        [NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]) return;

    gManagers = [NSHashTable weakObjectsHashTable];

    FGPSSwizzle(CLLocation.class, @selector(coordinate), (IMP)new_coordinate, (IMP *)&orig_coordinate);
    FGPSSwizzle(CLLocationManager.class, @selector(location), (IMP)new_location, (IMP *)&orig_location);
    FGPSSwizzle(CLLocationManager.class, @selector(startUpdatingLocation), (IMP)new_start, (IMP *)&orig_start);
    FGPSSwizzle(CLLocationManager.class, @selector(stopUpdatingLocation), (IMP)new_stop, (IMP *)&orig_stop);
    FGPSSwizzle(CLLocationManager.class, @selector(requestLocation), (IMP)new_request, (IMP *)&orig_request);

    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) { FGPSInstallOverlay(); }];
}
