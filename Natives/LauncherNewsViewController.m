#import "authenticator/BaseAuthenticator.h"
#import "installer/modpack/ModrinthAPI.h"
#import "LauncherMenuViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "UIImageView+AFNetworking.h"
#import "utils.h"

static NSString *const kTavernCDNBase = @"https://cdn.rexon-tech.cloud";
static NSString *const kTavernCobblePackURL = @"https://cdn.rexon-tech.cloud/cobbleverse-android.mrpack";
static NSString *const kTavernSmpPackURL = @"https://cdn.rexon-tech.cloud/smp-android.mrpack";
static NSString *const kTavernRpgURL = @"https://cdn.rexon-tech.cloud/rpg/";
static NSString *const kTavernIosSourceURL = @"https://cdn.rexon-tech.cloud/ios-source.json";

static NSString *const kPrefSelectedServer = @"tavern.selected_server";
static NSString *const kPrefRememberPw = @"tavern.remember_pw";
static NSString *const kPrefSavedPwPrefix = @"tavern.saved_pw.";

typedef NS_ENUM(NSInteger, TavernServerKind) {
    TavernServerCobbleverse = 0,
    TavernServerSMP = 1,
    TavernServerRPG = 2,
};

@interface LauncherNewsViewController () <UITextFieldDelegate>
@property(nonatomic, strong) CAGradientLayer *bgGradient;
@property(nonatomic, strong) UIScrollView *scrollView;

@property(nonatomic, strong) UIButton *updateBannerButton;
@property(nonatomic, copy) NSString *remoteUpdateURL;

@property(nonatomic, strong) UILabel *subtitleLabel;
@property(nonatomic, strong) UIButton *cobbleCard;
@property(nonatomic, strong) UIButton *smpCard;
@property(nonatomic, strong) UIButton *rpgCard;

@property(nonatomic, strong) UIView *rpgPanel;
@property(nonatomic, strong) UIStackView *playPanelStack;

@property(nonatomic, strong) UIControl *accountCard;
@property(nonatomic, strong) UIImageView *avatarView;
@property(nonatomic, strong) UILabel *accountTitleLabel;
@property(nonatomic, strong) UILabel *accountSubLabel;

@property(nonatomic, strong) UIView *passwordBox;
@property(nonatomic, strong) UITextField *passwordField;
@property(nonatomic, strong) UIButton *showPwButton;
@property(nonatomic, strong) UISwitch *rememberSwitch;

@property(nonatomic, strong) UIButton *primaryButton;
@property(nonatomic, strong) UIButton *ctrlButton;
@property(nonatomic, strong) UIButton *syncButton;
@property(nonatomic, strong) UIButton *uninstallButton;
@property(nonatomic, strong) UILabel *statusLabel;
@property(nonatomic, strong) UILabel *ramWarnLabel;
@property(nonatomic, strong) UILabel *footerLabel;

@property(nonatomic, assign) TavernServerKind selectedServer;
@property(nonatomic, assign) BOOL installingPack;
@property(nonatomic, assign) BOOL authBusy;
@property(nonatomic, copy) NSString *installingServerId;
@property(nonatomic, copy) NSString *customStatusText;
@property(nonatomic, assign) BOOL customStatusIsError;
@end

@implementation LauncherNewsViewController

- (id)init {
    self = [super init];
    self.title = @"TavernCraft";
    return self;
}

- (NSString *)imageName {
    return @"MenuNews";
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:11/255.0 green:13/255.0 blue:19/255.0 alpha:1.0];

    NSString *savedSrv = [NSUserDefaults.standardUserDefaults stringForKey:kPrefSelectedServer];
    self.selectedServer = [savedSrv isEqualToString:@"smp"] ? TavernServerSMP : TavernServerCobbleverse;

    self.bgGradient = [CAGradientLayer layer];
    self.bgGradient.colors = @[
        (id)[UIColor colorWithRed:21/255.0 green:27/255.0 blue:43/255.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:11/255.0 green:13/255.0 blue:19/255.0 alpha:1.0].CGColor
    ];
    self.bgGradient.startPoint = CGPointMake(0.5, 0.0);
    self.bgGradient.endPoint = CGPointMake(0.5, 1.0);
    [self.view.layer insertSublayer:self.bgGradient atIndex:0];

    [self setupTavernHomeUI];

    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    dismissTap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:dismissTap];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshState) name:@"TavernCraftAccountUpdated" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(handleProfileUpdated) name:@"TavernCraftProfileUpdated" object:nil];

    self.navigationItem.leftBarButtonItem = self.splitViewController.displayModeButtonItem;
    self.navigationItem.rightBarButtonItem = [sidebarViewController drawAccountButton];
    self.navigationItem.leftItemsSupplementBackButton = YES;

    [self loadSavedPasswordForCurrentServer];
    [self refreshState];
    [self checkRemoteIOSUpdate];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshState];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.bgGradient.frame = self.view.bounds;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

#pragma mark - Server Helpers

- (NSString *)serverIdForKind:(TavernServerKind)kind {
    switch (kind) {
        case TavernServerSMP: return @"smp";
        case TavernServerRPG: return @"rpg";
        case TavernServerCobbleverse:
        default: return @"cobbleverse";
    }
}

- (NSString *)serverTitleForKind:(TavernServerKind)kind {
    switch (kind) {
        case TavernServerSMP: return @"TAVERNCRAFT SMP";
        case TavernServerRPG: return @"TAVERNCRAFT RPG";
        case TavernServerCobbleverse:
        default: return @"COBBLEVERSE";
    }
}

- (NSString *)serverHostForKind:(TavernServerKind)kind {
    return (kind == TavernServerSMP) ? @"smp.rexon-tech.cloud" : @"tavern.rexon-tech.cloud";
}

- (NSString *)packURLForKind:(TavernServerKind)kind {
    return (kind == TavernServerSMP) ? kTavernSmpPackURL : kTavernCobblePackURL;
}

- (NSString *)installTitleForKind:(TavernServerKind)kind {
    return (kind == TavernServerSMP) ? @"TavernCraft SMP Mobile" : @"TavernCraft Cobbleverse Mobile";
}

- (NSArray<NSString *> *)candidateProfileNamesForKind:(TavernServerKind)kind {
    if (kind == TavernServerSMP) {
        return @[@"TavernCraft SMP Mobile"];
    }
    return @[@"TavernCraft Cobbleverse Mobile", @"TavernCraft Mobile Lite"];
}

- (NSString *)installedProfileNameForKind:(TavernServerKind)kind {
    if (kind == TavernServerRPG) return nil;
    NSDictionary *profiles = PLProfiles.current.profiles;
    NSString *gameDirRoot = [NSString stringWithUTF8String:getenv("GAME_DIR") ?: ""];
    for (NSString *candidate in [self candidateProfileNamesForKind:kind]) {
        NSDictionary *prof = profiles[candidate];
        if (![prof isKindOfClass:NSDictionary.class]) continue;
        NSString *verId = prof[@"lastVersionId"];
        if (verId.length == 0) continue;
        NSString *jsonPath = [NSString stringWithFormat:@"%@/versions/%@/%@.json", gameDirRoot, verId, verId];
        if (![NSFileManager.defaultManager fileExistsAtPath:jsonPath]) continue;
        NSString *relDir = prof[@"gameDir"];
        if ([relDir isKindOfClass:NSString.class] && relDir.length > 0 && ![relDir isEqualToString:@"."]) {
            NSString *gdir = [gameDirRoot stringByAppendingPathComponent:relDir].stringByStandardizingPath;
            if (![NSFileManager.defaultManager fileExistsAtPath:gdir]) continue;
        }
        return candidate;
    }
    return nil;
}

- (void)loadSavedPasswordForCurrentServer {
    if (self.selectedServer == TavernServerRPG) return;
    NSString *srvId = [self serverIdForKind:self.selectedServer];
    BOOL rem = [NSUserDefaults.standardUserDefaults boolForKey:kPrefRememberPw];
    self.rememberSwitch.on = rem;
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:[kPrefSavedPwPrefix stringByAppendingString:srvId]] ?: @"";
    self.passwordField.text = rem ? saved : @"";
}

- (void)persistPasswordIfNeeded:(NSString *)pw forKind:(TavernServerKind)kind {
    NSString *srvId = [self serverIdForKind:kind];
    NSString *key = [kPrefSavedPwPrefix stringByAppendingString:srvId];
    BOOL rem = self.rememberSwitch.isOn;
    [NSUserDefaults.standardUserDefaults setBool:rem forKey:kPrefRememberPw];
    if (rem && pw.length > 0) {
        [NSUserDefaults.standardUserDefaults setObject:pw forKey:key];
    } else if (!rem) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    }
    [NSUserDefaults.standardUserDefaults synchronize];
}

#pragma mark - UI Construction

- (void)setupTavernHomeUI {
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:self.scrollView];

    UIView *container = [[UIView alloc] init];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:container];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 10.0;
    [container addSubview:stack];

    // 1. TavernCraft Logo (190 x 88)
    UIImage *logoImg = [UIImage imageNamed:@"taverncraft_logo.png"] ?: [UIImage imageNamed:@"AppLogo"];
    UIImageView *logoView = [[UIImageView alloc] initWithImage:logoImg];
    logoView.translatesAutoresizingMaskIntoConstraints = NO;
    logoView.contentMode = UIViewContentModeScaleAspectFit;
    [NSLayoutConstraint activateConstraints:@[
        [logoView.widthAnchor constraintEqualToConstant:190],
        [logoView.heightAnchor constraintEqualToConstant:88],
    ]];
    [stack addArrangedSubview:logoView];

    // 2. Subtitle + App Version
    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.textColor = [UIColor colorWithRed:139/255.0 green:149/255.0 blue:173/255.0 alpha:1.0];
    self.subtitleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    [stack addArrangedSubview:self.subtitleLabel];

    // 2.5 In-App Update Banner (hidden unless newer iOS build exists on ios-source.json)
    self.updateBannerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.updateBannerButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.updateBannerButton.backgroundColor = [UIColor colorWithRed:120/255.0 green:53/255.0 blue:15/255.0 alpha:0.9];
    self.updateBannerButton.layer.cornerRadius = 8.0;
    self.updateBannerButton.layer.borderWidth = 1.0;
    self.updateBannerButton.layer.borderColor = [UIColor colorWithRed:245/255.0 green:158/255.0 blue:11/255.0 alpha:1.0].CGColor;
    [self.updateBannerButton setTitleColor:[UIColor colorWithRed:254/255.0 green:243/255.0 blue:199/255.0 alpha:1.0] forState:UIControlStateNormal];
    self.updateBannerButton.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    self.updateBannerButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.updateBannerButton.contentEdgeInsets = UIEdgeInsetsMake(6, 10, 6, 10);
    self.updateBannerButton.hidden = YES;
    [self.updateBannerButton addTarget:self action:@selector(onTapUpdateBanner) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:self.updateBannerButton];

    // 3. Server Selector Row (Cobbleverse + SMP) + RPG Wide Card
    UIStackView *srvRow = [[UIStackView alloc] init];
    srvRow.translatesAutoresizingMaskIntoConstraints = NO;
    srvRow.axis = UILayoutConstraintAxisHorizontal;
    srvRow.distribution = UIStackViewDistributionFillEqually;
    srvRow.spacing = 8.0;

    self.cobbleCard = [self makeServerCard:@"COBBLEVERSE" meta:@"1.21.1 • Pokémon" tag:TavernServerCobbleverse];
    self.smpCard = [self makeServerCard:@"TAVERNCRAFT SMP" meta:@"1.21.4 • Thuần SMP" tag:TavernServerSMP];
    [srvRow addArrangedSubview:self.cobbleCard];
    [srvRow addArrangedSubview:self.smpCard];
    [srvRow.heightAnchor constraintEqualToConstant:54].active = YES;
    [stack addArrangedSubview:srvRow];

    self.rpgCard = [UIButton buttonWithType:UIButtonTypeCustom];
    self.rpgCard.translatesAutoresizingMaskIntoConstraints = NO;
    self.rpgCard.layer.cornerRadius = 10.0;
    self.rpgCard.layer.borderWidth = 1.0;
    self.rpgCard.tag = TavernServerRPG;
    [self.rpgCard addTarget:self action:@selector(onSelectServerCard:) forControlEvents:UIControlEventTouchUpInside];
    [self configureWideRpgCardContent:self.rpgCard];
    [self.rpgCard.heightAnchor constraintEqualToConstant:40].active = YES;
    [stack addArrangedSubview:self.rpgCard];

    // 4. RPG Coming Soon Panel
    self.rpgPanel = [[UIView alloc] init];
    self.rpgPanel.translatesAutoresizingMaskIntoConstraints = NO;
    self.rpgPanel.backgroundColor = [UIColor colorWithRed:17/255.0 green:24/255.0 blue:39/255.0 alpha:1.0];
    self.rpgPanel.layer.cornerRadius = 12.0;
    self.rpgPanel.layer.borderWidth = 1.0;
    self.rpgPanel.layer.borderColor = [UIColor colorWithRed:40/255.0 green:50/255.0 blue:74/255.0 alpha:1.0].CGColor;
    self.rpgPanel.hidden = YES;

    UIStackView *rpgInner = [[UIStackView alloc] init];
    rpgInner.translatesAutoresizingMaskIntoConstraints = NO;
    rpgInner.axis = UILayoutConstraintAxisVertical;
    rpgInner.spacing = 8.0;
    rpgInner.alignment = UIStackViewAlignmentFill;

    UILabel *rpgTitle = [[UILabel alloc] init];
    rpgTitle.text = @"TAVERNCRAFT RPG";
    rpgTitle.textAlignment = NSTextAlignmentCenter;
    rpgTitle.textColor = [UIColor colorWithRed:245/255.0 green:185/255.0 blue:66/255.0 alpha:1.0];
    rpgTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightHeavy];

    UILabel *rpgDesc = [[UILabel alloc] init];
    rpgDesc.text = @"Thế giới MMORPG Fantasy đang được hoàn thiện. Xem lộ trình & giới thiệu sớm:";
    rpgDesc.textAlignment = NSTextAlignmentCenter;
    rpgDesc.numberOfLines = 0;
    rpgDesc.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
    rpgDesc.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];

    UIButton *rpgWebBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    rpgWebBtn.backgroundColor = [UIColor colorWithRed:245/255.0 green:158/255.0 blue:11/255.0 alpha:1.0];
    rpgWebBtn.layer.cornerRadius = 10.0;
    [rpgWebBtn setTitle:@"XEM GIỚI THIỆU" forState:UIControlStateNormal];
    [rpgWebBtn setTitleColor:[UIColor colorWithRed:11/255.0 green:13/255.0 blue:19/255.0 alpha:1.0] forState:UIControlStateNormal];
    rpgWebBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightHeavy];
    [rpgWebBtn.heightAnchor constraintEqualToConstant:42].active = YES;
    [rpgWebBtn addTarget:self action:@selector(onTapRpgWeb) forControlEvents:UIControlEventTouchUpInside];

    [rpgInner addArrangedSubview:rpgTitle];
    [rpgInner addArrangedSubview:rpgDesc];
    [rpgInner addArrangedSubview:rpgWebBtn];
    [self.rpgPanel addSubview:rpgInner];
    [NSLayoutConstraint activateConstraints:@[
        [rpgInner.topAnchor constraintEqualToAnchor:self.rpgPanel.topAnchor constant:14],
        [rpgInner.bottomAnchor constraintEqualToAnchor:self.rpgPanel.bottomAnchor constant:-14],
        [rpgInner.leadingAnchor constraintEqualToAnchor:self.rpgPanel.leadingAnchor constant:14],
        [rpgInner.trailingAnchor constraintEqualToAnchor:self.rpgPanel.trailingAnchor constant:-14],
    ]];
    [stack addArrangedSubview:self.rpgPanel];

    // 5. Playable Server Panel
    self.playPanelStack = [[UIStackView alloc] init];
    self.playPanelStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.playPanelStack.axis = UILayoutConstraintAxisVertical;
    self.playPanelStack.alignment = UIStackViewAlignmentFill;
    self.playPanelStack.spacing = 10.0;

    // 5a. Account Selector Card
    self.accountCard = [[UIControl alloc] init];
    self.accountCard.translatesAutoresizingMaskIntoConstraints = NO;
    self.accountCard.backgroundColor = [UIColor colorWithRed:20/255.0 green:24/255.0 blue:36/255.0 alpha:1.0];
    self.accountCard.layer.cornerRadius = 11.0;
    self.accountCard.layer.borderWidth = 1.0;
    self.accountCard.layer.borderColor = [UIColor colorWithRed:40/255.0 green:50/255.0 blue:74/255.0 alpha:1.0].CGColor;
    [self.accountCard addTarget:self action:@selector(onTapAccountCard:) forControlEvents:UIControlEventTouchUpInside];

    self.avatarView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"DefaultAccount"]];
    self.avatarView.translatesAutoresizingMaskIntoConstraints = NO;
    self.avatarView.contentMode = UIViewContentModeScaleAspectFill;
    self.avatarView.clipsToBounds = YES;
    self.avatarView.layer.cornerRadius = 6.0;
    [self.accountCard addSubview:self.avatarView];

    UIStackView *accTextStack = [[UIStackView alloc] init];
    accTextStack.translatesAutoresizingMaskIntoConstraints = NO;
    accTextStack.axis = UILayoutConstraintAxisVertical;
    accTextStack.spacing = 2.0;
    accTextStack.userInteractionEnabled = NO;

    self.accountTitleLabel = [[UILabel alloc] init];
    self.accountTitleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightBold];
    [accTextStack addArrangedSubview:self.accountTitleLabel];

    self.accountSubLabel = [[UILabel alloc] init];
    self.accountSubLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.accountSubLabel.textColor = [UIColor colorWithRed:139/255.0 green:149/255.0 blue:173/255.0 alpha:1.0];
    self.accountSubLabel.numberOfLines = 1;
    [accTextStack addArrangedSubview:self.accountSubLabel];
    [self.accountCard addSubview:accTextStack];

    UILabel *changeLbl = [[UILabel alloc] init];
    changeLbl.translatesAutoresizingMaskIntoConstraints = NO;
    changeLbl.text = @"Đổi";
    changeLbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    changeLbl.textColor = [UIColor colorWithRed:56/255.0 green:189/255.0 blue:248/255.0 alpha:1.0];
    changeLbl.userInteractionEnabled = NO;
    [self.accountCard addSubview:changeLbl];

    [NSLayoutConstraint activateConstraints:@[
        [self.avatarView.leadingAnchor constraintEqualToAnchor:self.accountCard.leadingAnchor constant:12],
        [self.avatarView.centerYAnchor constraintEqualToAnchor:self.accountCard.centerYAnchor],
        [self.avatarView.widthAnchor constraintEqualToConstant:28],
        [self.avatarView.heightAnchor constraintEqualToConstant:28],

        [accTextStack.leadingAnchor constraintEqualToAnchor:self.avatarView.trailingAnchor constant:10],
        [accTextStack.centerYAnchor constraintEqualToAnchor:self.accountCard.centerYAnchor],
        [accTextStack.trailingAnchor constraintLessThanOrEqualToAnchor:changeLbl.leadingAnchor constant:-8],

        [changeLbl.trailingAnchor constraintEqualToAnchor:self.accountCard.trailingAnchor constant:-12],
        [changeLbl.centerYAnchor constraintEqualToAnchor:self.accountCard.centerYAnchor],

        [self.accountCard.heightAnchor constraintEqualToConstant:52],
    ]];
    [self.playPanelStack addArrangedSubview:self.accountCard];

    // 5b. Password Field (TavernSSO auto-login)
    self.passwordBox = [[UIView alloc] init];
    self.passwordBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.passwordBox.backgroundColor = [UIColor colorWithRed:17/255.0 green:24/255.0 blue:39/255.0 alpha:1.0];
    self.passwordBox.layer.cornerRadius = 10.0;
    self.passwordBox.layer.borderWidth = 1.0;
    self.passwordBox.layer.borderColor = [UIColor colorWithRed:40/255.0 green:50/255.0 blue:74/255.0 alpha:1.0].CGColor;

    self.passwordField = [[UITextField alloc] init];
    self.passwordField.translatesAutoresizingMaskIntoConstraints = NO;
    self.passwordField.secureTextEntry = YES;
    self.passwordField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.passwordField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.passwordField.textColor = UIColor.whiteColor;
    self.passwordField.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.passwordField.returnKeyType = UIReturnKeyDone;
    self.passwordField.delegate = self;
    self.passwordField.attributedPlaceholder = [[NSAttributedString alloc]
        initWithString:@"Mật khẩu tài khoản (tự đăng nhập)..."
            attributes:@{NSForegroundColorAttributeName: [UIColor colorWithRed:100/255.0 green:116/255.0 blue:139/255.0 alpha:1.0]}];
    [self.passwordField addTarget:self action:@selector(onPasswordChanged) forControlEvents:UIControlEventEditingChanged];

    self.showPwButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.showPwButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.showPwButton setTitle:@"Hiện" forState:UIControlStateNormal];
    [self.showPwButton setTitleColor:[UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0] forState:UIControlStateNormal];
    self.showPwButton.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    [self.showPwButton addTarget:self action:@selector(onToggleShowPassword) forControlEvents:UIControlEventTouchUpInside];

    [self.passwordBox addSubview:self.passwordField];
    [self.passwordBox addSubview:self.showPwButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.passwordBox.heightAnchor constraintEqualToConstant:42],
        [self.passwordField.leadingAnchor constraintEqualToAnchor:self.passwordBox.leadingAnchor constant:12],
        [self.passwordField.topAnchor constraintEqualToAnchor:self.passwordBox.topAnchor],
        [self.passwordField.bottomAnchor constraintEqualToAnchor:self.passwordBox.bottomAnchor],
        [self.showPwButton.leadingAnchor constraintEqualToAnchor:self.passwordField.trailingAnchor constant:6],
        [self.showPwButton.trailingAnchor constraintEqualToAnchor:self.passwordBox.trailingAnchor constant:-10],
        [self.showPwButton.centerYAnchor constraintEqualToAnchor:self.passwordBox.centerYAnchor],
        [self.showPwButton.widthAnchor constraintGreaterThanOrEqualToConstant:36],
    ]];
    [self.playPanelStack addArrangedSubview:self.passwordBox];

    // 5c. Remember password row
    UIView *remRow = [[UIView alloc] init];
    remRow.translatesAutoresizingMaskIntoConstraints = NO;
    self.rememberSwitch = [[UISwitch alloc] init];
    self.rememberSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    self.rememberSwitch.transform = CGAffineTransformMakeScale(0.75, 0.75);
    self.rememberSwitch.onTintColor = [UIColor colorWithRed:56/255.0 green:189/255.0 blue:248/255.0 alpha:1.0];
    [self.rememberSwitch addTarget:self action:@selector(onRememberSwitchChanged) forControlEvents:UIControlEventValueChanged];

    UILabel *remLabel = [[UILabel alloc] init];
    remLabel.translatesAutoresizingMaskIntoConstraints = NO;
    remLabel.text = @"Nhớ mật khẩu để vào game nhanh";
    remLabel.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
    remLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];

    [remRow addSubview:self.rememberSwitch];
    [remRow addSubview:remLabel];
    [NSLayoutConstraint activateConstraints:@[
        [remRow.heightAnchor constraintEqualToConstant:28],
        [self.rememberSwitch.leadingAnchor constraintEqualToAnchor:remRow.leadingAnchor constant:-4],
        [self.rememberSwitch.centerYAnchor constraintEqualToAnchor:remRow.centerYAnchor],
        [remLabel.leadingAnchor constraintEqualToAnchor:self.rememberSwitch.trailingAnchor constant:4],
        [remLabel.trailingAnchor constraintLessThanOrEqualToAnchor:remRow.trailingAnchor],
        [remLabel.centerYAnchor constraintEqualToAnchor:remRow.centerYAnchor],
    ]];
    [self.playPanelStack addArrangedSubview:remRow];

    // 5d. Primary INSTALL / PLAY Button
    self.primaryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.primaryButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.primaryButton.layer.cornerRadius = 11.0;
    self.primaryButton.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightHeavy];
    [self.primaryButton setTitleColor:[UIColor colorWithRed:11/255.0 green:13/255.0 blue:19/255.0 alpha:1.0] forState:UIControlStateNormal];
    [self.primaryButton addTarget:self action:@selector(onTapPrimary:) forControlEvents:UIControlEventTouchUpInside];
    [self.primaryButton.heightAnchor constraintEqualToConstant:46].active = YES;
    [self.playPanelStack addArrangedSubview:self.primaryButton];

    // 5e. Secondary Quick Actions Row: [Bố cục phím] [Cập nhật gói] [Gỡ cài đặt]
    UIStackView *secRow = [[UIStackView alloc] init];
    secRow.translatesAutoresizingMaskIntoConstraints = NO;
    secRow.axis = UILayoutConstraintAxisHorizontal;
    secRow.distribution = UIStackViewDistributionFillEqually;
    secRow.spacing = 8.0;

    self.ctrlButton = [self makeSecondaryButton:@"Bố cục phím" action:@selector(onTapControls)];
    self.syncButton = [self makeSecondaryButton:@"Cập nhật gói" action:@selector(onTapUpdatePack)];
    self.uninstallButton = [self makeSecondaryButton:@"Gỡ cài đặt" action:@selector(onTapUninstall)];
    [self.uninstallButton setTitleColor:[UIColor colorWithRed:252/255.0 green:165/255.0 blue:165/255.0 alpha:1.0] forState:UIControlStateNormal];
    self.uninstallButton.layer.borderColor = [UIColor colorWithRed:248/255.0 green:113/255.0 blue:113/255.0 alpha:0.4].CGColor;
    self.uninstallButton.backgroundColor = [UIColor colorWithRed:127/255.0 green:29/255.0 blue:29/255.0 alpha:0.22];

    [secRow addArrangedSubview:self.ctrlButton];
    [secRow addArrangedSubview:self.syncButton];
    [secRow addArrangedSubview:self.uninstallButton];
    [secRow.heightAnchor constraintEqualToConstant:36].active = YES;
    [self.playPanelStack addArrangedSubview:secRow];

    [stack addArrangedSubview:self.playPanelStack];

    // 6. Status Label
    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    self.statusLabel.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 3;
    [stack addArrangedSubview:self.statusLabel];

    // 7. RAM Warning (for < 5GB devices)
    self.ramWarnLabel = [[UILabel alloc] init];
    self.ramWarnLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    self.ramWarnLabel.textColor = [UIColor colorWithRed:245/255.0 green:185/255.0 blue:66/255.0 alpha:1.0];
    self.ramWarnLabel.textAlignment = NSTextAlignmentCenter;
    self.ramWarnLabel.numberOfLines = 2;
    double physGB = (double)NSProcessInfo.processInfo.physicalMemory / (1024.0 * 1024.0 * 1024.0);
    if (physGB < 5.2) {
        self.ramWarnLabel.text = [NSString stringWithFormat:@"⚠ Máy bạn có %.1fGB RAM (khuyến nghị 6GB+ & bật Increased Memory Limit)", physGB];
        self.ramWarnLabel.hidden = NO;
    } else {
        self.ramWarnLabel.hidden = YES;
    }
    [stack addArrangedSubview:self.ramWarnLabel];

    // 8. Footer
    NSString *appVer = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"2.9.0";
    self.footerLabel = [[UILabel alloc] init];
    self.footerLabel.text = [NSString stringWithFormat:@"TAVERNCRAFT NETWORK • iOS v%@", appVer];
    self.footerLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
    self.footerLabel.textColor = [UIColor colorWithRed:100/255.0 green:116/255.0 blue:139/255.0 alpha:1.0];
    [stack addArrangedSubview:self.footerLabel];

    // Layout constraints
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *maxW = [stack.widthAnchor constraintLessThanOrEqualToConstant:390];
    NSLayoutConstraint *prefW = [stack.widthAnchor constraintEqualToAnchor:container.widthAnchor constant:-36];
    prefW.priority = UILayoutPriorityDefaultHigh;

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],

        [container.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor],
        [container.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor],
        [container.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor],
        [container.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor],
        [container.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor],
        [container.heightAnchor constraintGreaterThanOrEqualToAnchor:self.scrollView.frameLayoutGuide.heightAnchor],

        [stack.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:container.centerYAnchor],
        [stack.topAnchor constraintGreaterThanOrEqualToAnchor:container.topAnchor constant:14],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:container.bottomAnchor constant:-14],
        maxW,
        prefW,

        [self.updateBannerButton.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [srvRow.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [self.rpgCard.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [self.rpgPanel.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [self.playPanelStack.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
    ]];
}

- (UIButton *)makeServerCard:(NSString *)title meta:(NSString *)meta tag:(TavernServerKind)tag {
    UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = 10.0;
    card.layer.borderWidth = 1.2;
    card.tag = tag;
    [card addTarget:self action:@selector(onSelectServerCard:) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *inner = [[UIStackView alloc] init];
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 2.0;
    inner.userInteractionEnabled = NO;

    UIStackView *topRow = [[UIStackView alloc] init];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 6.0;
    topRow.alignment = UIStackViewAlignmentCenter;

    UILabel *badge = [[UILabel alloc] init];
    badge.text = @"ONLINE";
    badge.font = [UIFont systemFontOfSize:8.5 weight:UIFontWeightBold];
    badge.textColor = [UIColor colorWithRed:74/255.0 green:222/255.0 blue:128/255.0 alpha:1.0];

    [topRow addArrangedSubview:badge];

    UILabel *nameLbl = [[UILabel alloc] init];
    nameLbl.text = title;
    nameLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightHeavy];
    nameLbl.textColor = UIColor.whiteColor;
    nameLbl.adjustsFontSizeToFitWidth = YES;

    UILabel *metaLbl = [[UILabel alloc] init];
    metaLbl.text = meta;
    metaLbl.font = [UIFont systemFontOfSize:9.5 weight:UIFontWeightRegular];
    metaLbl.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];

    [inner addArrangedSubview:topRow];
    [inner addArrangedSubview:nameLbl];
    [inner addArrangedSubview:metaLbl];

    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
    ]];
    return card;
}

- (void)configureWideRpgCardContent:(UIButton *)card {
    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    titleLbl.text = @"TAVERNCRAFT RPG • 1.20.6";
    titleLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightHeavy];
    titleLbl.textColor = UIColor.whiteColor;
    titleLbl.userInteractionEnabled = NO;

    UILabel *pillLbl = [[UILabel alloc] init];
    pillLbl.translatesAutoresizingMaskIntoConstraints = NO;
    pillLbl.text = @"SẮP RA MẮT";
    pillLbl.font = [UIFont systemFontOfSize:9 weight:UIFontWeightBold];
    pillLbl.textColor = [UIColor colorWithRed:251/255.0 green:191/255.0 blue:36/255.0 alpha:1.0];
    pillLbl.userInteractionEnabled = NO;

    [card addSubview:titleLbl];
    [card addSubview:pillLbl];
    [NSLayoutConstraint activateConstraints:@[
        [titleLbl.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [titleLbl.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [pillLbl.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [pillLbl.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
    ]];
}

- (UIButton *)makeSecondaryButton:(NSString *)title action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.backgroundColor = [UIColor colorWithRed:20/255.0 green:27/255.0 blue:44/255.0 alpha:1.0];
    btn.layer.cornerRadius = 9.0;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithRed:40/255.0 green:50/255.0 blue:74/255.0 alpha:1.0].CGColor;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor colorWithRed:203/255.0 green:213/255.0 blue:225/255.0 alpha:1.0] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    btn.titleLabel.adjustsFontSizeToFitWidth = YES;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

#pragma mark - State & UI Refresh

- (void)styleServerCard:(UIButton *)card selected:(BOOL)selected accent:(UIColor *)accent {
    card.backgroundColor = selected
        ? [UIColor colorWithRed:30/255.0 green:41/255.0 blue:59/255.0 alpha:1.0]
        : [UIColor colorWithRed:17/255.0 green:24/255.0 blue:39/255.0 alpha:1.0];
    card.layer.borderWidth = selected ? 1.8 : 1.0;
    card.layer.borderColor = selected
        ? accent.CGColor
        : [UIColor colorWithRed:36/255.0 green:48/255.0 blue:71/255.0 alpha:1.0].CGColor;
}

- (void)refreshState {
    UIColor *sky = [UIColor colorWithRed:56/255.0 green:189/255.0 blue:248/255.0 alpha:1.0];
    UIColor *amber = [UIColor colorWithRed:245/255.0 green:158/255.0 blue:11/255.0 alpha:1.0];

    [self styleServerCard:self.cobbleCard selected:(self.selectedServer == TavernServerCobbleverse) accent:sky];
    [self styleServerCard:self.smpCard selected:(self.selectedServer == TavernServerSMP) accent:sky];
    [self styleServerCard:self.rpgCard selected:(self.selectedServer == TavernServerRPG) accent:amber];

    if (self.selectedServer == TavernServerCobbleverse) {
        self.subtitleLabel.text = @"MINECRAFT 1.21.1 • FABRIC • POKÉMON";
    } else if (self.selectedServer == TavernServerSMP) {
        self.subtitleLabel.text = @"MINECRAFT 1.21.4 • THUẦN SMP • VOICE CHAT";
    } else {
        self.subtitleLabel.text = @"MINECRAFT 1.20.6 • MMORPG FANTASY";
    }

    BOOL isRpg = (self.selectedServer == TavernServerRPG);
    self.rpgPanel.hidden = !isRpg;
    self.playPanelStack.hidden = isRpg;

    NSDictionary *auth = BaseAuthenticator.current.authData;
    if (auth != nil && [auth[@"username"] length] > 0) {
        NSString *uname = auth[@"username"];
        if ([uname hasPrefix:@"Demo."]) uname = [uname substringFromIndex:5];
        self.accountTitleLabel.text = uname;
        self.accountTitleLabel.textColor = UIColor.whiteColor;
        self.accountSubLabel.text = auth[@"xboxGamertag"] ? @"Tài khoản Microsoft (Bản quyền)" : @"Tài khoản Offline (TavernSSO)";
        NSString *pic = [auth[@"profilePicURL"] stringByReplacingOccurrencesOfString:@"\\/" withString:@"/"];
        if (pic.length > 0) {
            [self.avatarView setImageWithURL:[NSURL URLWithString:pic] placeholderImage:[UIImage imageNamed:@"DefaultAccount"]];
        } else {
            self.avatarView.image = [UIImage imageNamed:@"DefaultAccount"];
        }
    } else {
        self.accountTitleLabel.text = @"Chưa có tài khoản";
        self.accountTitleLabel.textColor = [UIColor colorWithRed:245/255.0 green:185/255.0 blue:66/255.0 alpha:1.0];
        self.accountSubLabel.text = @"Chạm để nhập tên hoặc đăng nhập Microsoft";
        self.avatarView.image = [UIImage imageNamed:@"DefaultAccount"];
    }

    if (isRpg) {
        self.statusLabel.text = @"";
        return;
    }

    BOOL installed = ([self installedProfileNameForKind:self.selectedServer] != nil);
    BOOL busy = (self.installingPack || self.authBusy);
    NSString *srvTitle = [self serverTitleForKind:self.selectedServer];
    NSString *srvHost = [self serverHostForKind:self.selectedServer];

    self.cobbleCard.enabled = !busy;
    self.smpCard.enabled = !busy;
    self.rpgCard.enabled = !busy;
    self.syncButton.enabled = !busy;
    self.uninstallButton.enabled = (!busy && installed);
    self.uninstallButton.alpha = self.uninstallButton.enabled ? 1.0 : 0.4;

    if (self.installingPack) {
        [self.primaryButton setTitle:@"ĐANG TẢI..." forState:UIControlStateNormal];
        self.primaryButton.backgroundColor = [UIColor colorWithRed:56/255.0 green:193/255.0 blue:114/255.0 alpha:0.7];
        self.primaryButton.enabled = NO;
        self.statusLabel.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
        self.statusLabel.text = [NSString stringWithFormat:@"Đang tải gói %@ từ CDN (xem tiến độ ở thanh dưới)...", srvTitle];
    } else if (self.authBusy) {
        [self.primaryButton setTitle:@"ĐANG XÁC THỰC..." forState:UIControlStateNormal];
        self.primaryButton.backgroundColor = [UIColor colorWithRed:226/255.0 green:232/255.0 blue:240/255.0 alpha:0.85];
        self.primaryButton.enabled = NO;
        self.statusLabel.textColor = self.customStatusIsError
            ? [UIColor colorWithRed:248/255.0 green:113/255.0 blue:113/255.0 alpha:1.0]
            : [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
        self.statusLabel.text = self.customStatusText ?: @"Đang kiểm tra tài khoản...";
    } else if (installed) {
        [self.primaryButton setTitle:[NSString stringWithFormat:@"PLAY %@", srvTitle] forState:UIControlStateNormal];
        self.primaryButton.backgroundColor = UIColor.whiteColor;
        self.primaryButton.enabled = YES;
        if (self.customStatusText.length > 0) {
            self.statusLabel.textColor = self.customStatusIsError
                ? [UIColor colorWithRed:248/255.0 green:113/255.0 blue:113/255.0 alpha:1.0]
                : [UIColor colorWithRed:74/255.0 green:222/255.0 blue:128/255.0 alpha:1.0];
            self.statusLabel.text = self.customStatusText;
        } else {
            self.statusLabel.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
            self.statusLabel.text = [NSString stringWithFormat:@"✓ Sẵn sàng vào %@ (tự động đăng nhập SSO)", srvHost];
        }
    } else {
        [self.primaryButton setTitle:[NSString stringWithFormat:@"INSTALL %@", srvTitle] forState:UIControlStateNormal];
        self.primaryButton.backgroundColor = [UIColor colorWithRed:56/255.0 green:193/255.0 blue:114/255.0 alpha:1.0];
        self.primaryButton.enabled = YES;
        if (self.customStatusText.length > 0) {
            self.statusLabel.textColor = self.customStatusIsError
                ? [UIColor colorWithRed:248/255.0 green:113/255.0 blue:113/255.0 alpha:1.0]
                : [UIColor colorWithRed:74/255.0 green:222/255.0 blue:128/255.0 alpha:1.0];
            self.statusLabel.text = self.customStatusText;
        } else {
            self.statusLabel.textColor = [UIColor colorWithRed:148/255.0 green:163/255.0 blue:184/255.0 alpha:1.0];
            self.statusLabel.text = (self.selectedServer == TavernServerSMP)
                ? @"Chạm INSTALL để tải gói TavernCraft SMP (1.21.4)"
                : @"Chạm INSTALL để tải gói Cobbleverse Mobile (1.21.1)";
        }
    }
}

#pragma mark - Actions

- (void)onSelectServerCard:(UIButton *)sender {
    if (self.installingPack || self.authBusy) return;
    TavernServerKind kind = (TavernServerKind)sender.tag;
    self.selectedServer = kind;
    if (kind != TavernServerRPG) {
        [NSUserDefaults.standardUserDefaults setObject:[self serverIdForKind:kind] forKey:kPrefSelectedServer];
        [NSUserDefaults.standardUserDefaults synchronize];
        [self loadSavedPasswordForCurrentServer];
    }
    self.customStatusText = nil;
    self.customStatusIsError = NO;
    [self refreshState];
}

- (void)onTapRpgWeb {
    NSURL *url = [NSURL URLWithString:kTavernRpgURL];
    if (url) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

- (void)onTapUpdateBanner {
    if (self.remoteUpdateURL.length == 0) return;
    NSURL *url = [NSURL URLWithString:self.remoteUpdateURL];
    if (url) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

- (void)onPasswordChanged {
    self.customStatusText = nil;
    self.customStatusIsError = NO;
    if (self.rememberSwitch.isOn && self.selectedServer != TavernServerRPG) {
        NSString *key = [kPrefSavedPwPrefix stringByAppendingString:[self serverIdForKind:self.selectedServer]];
        [NSUserDefaults.standardUserDefaults setObject:(self.passwordField.text ?: @"") forKey:key];
    }
    [self refreshState];
}

- (void)onRememberSwitchChanged {
    if (self.selectedServer == TavernServerRPG) return;
    [self persistPasswordIfNeeded:(self.passwordField.text ?: @"") forKind:self.selectedServer];
}

- (void)onToggleShowPassword {
    BOOL wasFirstResponder = self.passwordField.isFirstResponder;
    self.passwordField.secureTextEntry = !self.passwordField.secureTextEntry;
    [self.showPwButton setTitle:(self.passwordField.secureTextEntry ? @"Hiện" : @"Ẩn") forState:UIControlStateNormal];
    if (wasFirstResponder) {
        NSString *txt = self.passwordField.text;
        self.passwordField.text = @"";
        self.passwordField.text = txt;
    }
}

- (void)onTapAccountCard:(UIControl *)sender {
    [sidebarViewController selectAccount:(UIButton *)sender];
}

- (void)onTapControls {
    LauncherNavigationController *nav = (LauncherNavigationController *)self.navigationController;
    [nav enterCustomControls];
}

- (void)onTapUpdatePack {
    if (self.installingPack || self.authBusy || self.selectedServer == TavernServerRPG) return;
    [self startModpackInstallForKind:self.selectedServer];
}

- (void)onTapPrimary:(UIButton *)sender {
    if (self.installingPack || self.authBusy || self.selectedServer == TavernServerRPG) return;

    NSString *profileName = [self installedProfileNameForKind:self.selectedServer];
    if (profileName == nil) {
        [self startModpackInstallForKind:self.selectedServer];
        return;
    }

    NSDictionary *auth = BaseAuthenticator.current.authData;
    NSString *username = auth[@"username"];
    if (BaseAuthenticator.current == nil || username.length == 0) {
        [sidebarViewController selectAccount:sender];
        return;
    }
    if ([username hasPrefix:@"Demo."]) {
        username = [username substringFromIndex:5];
    }

    NSString *pw = [self.passwordField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if (pw.length < 4 || [pw rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet].location != NSNotFound) {
        self.customStatusIsError = YES;
        self.customStatusText = @"Nhập mật khẩu (tối thiểu 4 ký tự, không dấu cách)!";
        [self refreshState];
        [self.passwordField becomeFirstResponder];
        return;
    }

    [self dismissKeyboard];
    TavernServerKind srvKind = self.selectedServer;
    NSString *srvId = [self serverIdForKind:srvKind];
    self.authBusy = YES;
    self.customStatusIsError = NO;
    self.customStatusText = [NSString stringWithFormat:@"Đang kiểm tra tài khoản trên %@...", [self serverTitleForKind:srvKind]];
    [self refreshState];

    __weak typeof(self) weakSelf = self;
    [self callAuthEndpoint:@"/api/auth/login" serverId:srvId username:username password:pw completion:^(NSDictionary *res, NSString *errMsg) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;

            if (errMsg != nil) {
                strongSelf.authBusy = NO;
                strongSelf.customStatusIsError = YES;
                strongSelf.customStatusText = errMsg;
                [strongSelf refreshState];
                return;
            }

            NSString *status = res[@"status"];
            NSString *token = res[@"token"];
            NSString *msg = res[@"message"];

            if ([status isEqualToString:@"wrong_password"]) {
                strongSelf.authBusy = NO;
                strongSelf.customStatusIsError = YES;
                strongSelf.customStatusText = msg.length > 0 ? msg : @"Sai mật khẩu! Vui lòng kiểm tra lại.";
                [strongSelf refreshState];
                [strongSelf.passwordField becomeFirstResponder];
                return;
            }

            if ([status isEqualToString:@"not_registered"]) {
                strongSelf.authBusy = NO;
                strongSelf.customStatusIsError = NO;
                strongSelf.customStatusText = nil;
                [strongSelf refreshState];
                [strongSelf presentRegisterModalForServer:srvKind profileName:profileName username:username originalPassword:pw];
                return;
            }

            if ([status isEqualToString:@"ok"] && [token isKindOfClass:NSString.class] && token.length > 0) {
                [strongSelf launchServer:srvKind profileName:profileName password:pw ssoToken:token];
                return;
            }

            strongSelf.authBusy = NO;
            strongSelf.customStatusIsError = YES;
            strongSelf.customStatusText = msg.length > 0 ? msg : @"Không xác thực được tài khoản.";
            [strongSelf refreshState];
        });
    }];
}

- (void)presentRegisterModalForServer:(TavernServerKind)srvKind
                          profileName:(NSString *)profileName
                             username:(NSString *)username
                     originalPassword:(NSString *)origPw {
    NSString *title = @"Tạo tài khoản mới";
    NSString *msg = [NSString stringWithFormat:@"Nhân vật %@ chưa đăng ký trên %@.\nNhập lại mật khẩu để tạo tài khoản và vào game luôn (không cần /register):",
                     username, [self serverTitleForKind:srvKind]];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.secureTextEntry = YES;
        tf.placeholder = @"Nhập lại mật khẩu (tối thiểu 5 ký tự)...";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"TẠO & VÀO GAME" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *confirmPw = alert.textFields.firstObject.text ?: @"";
        if (confirmPw.length < 5) {
            strongSelf.customStatusIsError = YES;
            strongSelf.customStatusText = @"Mật khẩu đăng ký tối thiểu 5 ký tự!";
            [strongSelf refreshState];
            return;
        }
        if (![confirmPw isEqualToString:origPw]) {
            strongSelf.customStatusIsError = YES;
            strongSelf.customStatusText = @"Mật khẩu nhập lại chưa khớp!";
            [strongSelf refreshState];
            return;
        }

        strongSelf.authBusy = YES;
        strongSelf.customStatusIsError = NO;
        strongSelf.customStatusText = @"Đang tạo tài khoản...";
        [strongSelf refreshState];

        [strongSelf callAuthEndpoint:@"/api/auth/register" serverId:[strongSelf serverIdForKind:srvKind] username:username password:origPw completion:^(NSDictionary *res, NSString *errMsg) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) innerSelf = weakSelf;
                if (!innerSelf) return;
                if (errMsg != nil) {
                    innerSelf.authBusy = NO;
                    innerSelf.customStatusIsError = YES;
                    innerSelf.customStatusText = errMsg;
                    [innerSelf refreshState];
                    return;
                }
                NSString *status = res[@"status"];
                NSString *token = res[@"token"];
                NSString *rMsg = res[@"message"];
                if ([status isEqualToString:@"ok"] && [token isKindOfClass:NSString.class] && token.length > 0) {
                    [innerSelf launchServer:srvKind profileName:profileName password:origPw ssoToken:token];
                } else {
                    innerSelf.authBusy = NO;
                    innerSelf.customStatusIsError = YES;
                    innerSelf.customStatusText = rMsg.length > 0 ? rMsg : @"Không thể tạo tài khoản lúc này.";
                    [innerSelf refreshState];
                }
            });
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)launchServer:(TavernServerKind)srvKind profileName:(NSString *)profileName password:(NSString *)pw ssoToken:(NSString *)token {
    [self persistPasswordIfNeeded:pw forKind:srvKind];
    NSString *srvHost = [self serverHostForKind:srvKind];
    setPrefObject(@"general.taverncraft_quickplay_server", srvHost);
    setenv("TAVERN_SSO_TOKEN", token.UTF8String, 1);
    setenv("TAVERN_AUTOLOGIN_HOST", srvHost.UTF8String, 1);

    self.authBusy = NO;
    self.customStatusIsError = NO;
    self.customStatusText = nil;
    [self refreshState];

    LauncherNavigationController *nav = (LauncherNavigationController *)self.navigationController;
    PLProfiles.current.selectedProfileName = profileName;
    [PLProfiles.current save];
    [nav reloadProfileList];
    [nav launchMinecraft:self.primaryButton];
}

- (void)startModpackInstallForKind:(TavernServerKind)kind {
    if (self.installingPack || kind == TavernServerRPG) return;
    self.installingPack = YES;
    self.installingServerId = [self serverIdForKind:kind];
    self.customStatusText = nil;
    self.customStatusIsError = NO;
    [self refreshState];

    ModrinthAPI *api = [[ModrinthAPI alloc] init];
    NSDictionary *detail = @{
        @"title": [self installTitleForKind:kind],
        @"versionUrls": @[[self packURLForKind:kind]],
        @"versionSizes": @[@(0)],
        @"versionHashes": @[@""],
    };
    [NSNotificationCenter.defaultCenter postNotificationName:@"InstallModpack"
                                                      object:api
                                                    userInfo:@{@"detail": detail, @"index": @(0)}];
}

- (void)handleProfileUpdated {
    self.installingPack = NO;
    self.installingServerId = nil;
    [self refreshState];
}

#pragma mark - Clean Uninstall

- (void)onTapUninstall {
    if (self.installingPack || self.authBusy || self.selectedServer == TavernServerRPG) return;
    TavernServerKind srvKind = self.selectedServer;
    NSString *profileName = [self installedProfileNameForKind:srvKind];
    if (profileName == nil) return;

    NSString *title = @"Gỡ cài đặt";
    NSString *msg = [NSString stringWithFormat:@"Xóa mod, config và dữ liệu gói của %@ để tải mới lại từ đầu.",
                     [self serverTitleForKind:srvKind]];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Gỡ cài đặt (Giữ ảnh & map)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf performUninstallForKind:srvKind keepUserData:YES];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xóa sạch hoàn toàn" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf performUninstallForKind:srvKind keepUserData:NO];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performUninstallForKind:(TavernServerKind)srvKind keepUserData:(BOOL)keepUserData {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *gameDirRoot = [NSString stringWithUTF8String:getenv("GAME_DIR") ?: ""];
    if (gameDirRoot.length == 0) return;

    NSMutableSet<NSString *> *dirsToClean = [NSMutableSet set];
    for (NSString *candidate in [self candidateProfileNamesForKind:srvKind]) {
        NSDictionary *prof = PLProfiles.current.profiles[candidate];
        if ([prof isKindOfClass:NSDictionary.class]) {
            NSString *relDir = prof[@"gameDir"];
            if ([relDir isKindOfClass:NSString.class] && relDir.length > 0 && ![relDir isEqualToString:@"."]) {
                NSString *resolved = [gameDirRoot stringByAppendingPathComponent:relDir].stringByStandardizingPath;
                if ([resolved hasPrefix:[gameDirRoot stringByAppendingPathComponent:@"custom_gamedir"]]) {
                    [dirsToClean addObject:resolved];
                }
            }
        }
    }
    NSString *slug = [[[self installTitleForKind:srvKind] lowercaseString] stringByReplacingOccurrencesOfString:@" " withString:@"_"];
    [dirsToClean addObject:[gameDirRoot stringByAppendingPathComponent:[NSString stringWithFormat:@"custom_gamedir/%@", slug]]];
    if (srvKind == TavernServerCobbleverse) {
        [dirsToClean addObject:[gameDirRoot stringByAppendingPathComponent:@"custom_gamedir/taverncraft_mobile_lite"]];
    }

    for (NSString *targetDir in dirsToClean) {
        if (![fm fileExistsAtPath:targetDir]) continue;
        if (!keepUserData) {
            [fm removeItemAtPath:targetDir error:nil];
        } else {
            NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:targetDir error:nil];
            BOOL keptAny = NO;
            for (NSString *item in items) {
                NSString *low = item.lowercaseString;
                if ([low isEqualToString:@"saves"] || [low isEqualToString:@"screenshots"]) {
                    keptAny = YES;
                    continue;
                }
                [fm removeItemAtPath:[targetDir stringByAppendingPathComponent:item] error:nil];
            }
            if (!keptAny) {
                [fm removeItemAtPath:targetDir error:nil];
            }
        }
    }

    for (NSString *candidate in [self candidateProfileNamesForKind:srvKind]) {
        [PLProfiles.current.profiles removeObjectForKey:candidate];
    }
    if ([PLProfiles.current.selectedProfileName isEqualToString:[self installTitleForKind:srvKind]] ||
        [PLProfiles.current.selectedProfileName isEqualToString:@"TavernCraft Mobile Lite"]) {
        PLProfiles.current.selectedProfileName = PLProfiles.current.profiles.allKeys.firstObject;
    }
    [PLProfiles.current save];
    [(LauncherNavigationController *)self.navigationController reloadProfileList];

    self.customStatusIsError = NO;
    self.customStatusText = [NSString stringWithFormat:@"Đã gỡ cài đặt %@! Chạm INSTALL để tải lại.", [self serverTitleForKind:srvKind]];
    [self refreshState];
}

#pragma mark - Networking (SSO + ios-source.json Update Check)

- (void)callAuthEndpoint:(NSString *)endpoint
                serverId:(NSString *)serverId
                username:(NSString *)username
                password:(NSString *)password
              completion:(void (^)(NSDictionary *res, NSString *errMsg))completion {
    NSString *urlStr = [NSString stringWithFormat:@"%@%@", kTavernCDNBase, endpoint];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];

    NSDictionary *body = @{
        @"server_id": serverId ?: @"cobbleverse",
        @"username": username ?: @"",
        @"password": password ?: @"",
    };
    NSError *jsonErr = nil;
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:&jsonErr];
    if (jsonErr) {
        completion(nil, @"Lỗi đóng gói dữ liệu xác thực.");
        return;
    }

    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || data == nil) {
            completion(nil, @"Không kết nối được máy chủ xác thực. Vui lòng thử lại sau.");
            return;
        }
        NSError *parseErr = nil;
        NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseErr];
        if (parseErr || ![parsed isKindOfClass:NSDictionary.class]) {
            completion(nil, @"Phản hồi xác thực không hợp lệ.");
            return;
        }
        completion(parsed, nil);
    }];
    [task resume];
}

- (void)checkRemoteIOSUpdate {
    NSTimeInterval ts = NSDate.date.timeIntervalSince1970;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@?t=%.0f", kTavernIosSourceURL, ts]];
    if (!url) return;
    NSURLRequest *req = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:6.0];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || data == nil) return;
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![json isKindOfClass:NSDictionary.class]) return;
        NSArray *apps = json[@"apps"];
        if (![apps isKindOfClass:NSArray.class] || apps.count == 0) return;
        NSDictionary *app = apps.firstObject;
        if (![app isKindOfClass:NSDictionary.class]) return;
        NSString *remoteVer = app[@"version"];
        NSString *dlURL = app[@"downloadURL"];
        if (![remoteVer isKindOfClass:NSString.class] || ![dlURL isKindOfClass:NSString.class]) return;
        NSString *localVer = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"2.9.0";
        if ([LauncherNewsViewController isVersion:remoteVer newerThan:localVer]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.remoteUpdateURL = dlURL;
                [strongSelf.updateBannerButton setTitle:[NSString stringWithFormat:@"★ Có bản iOS mới v%@ — Chạm để tải ngay!", remoteVer]
                                               forState:UIControlStateNormal];
                strongSelf.updateBannerButton.hidden = NO;
            });
        }
    }] resume];
}

+ (BOOL)isVersion:(NSString *)remote newerThan:(NSString *)current {
    NSArray<NSString *> *rParts = [[remote stringByReplacingOccurrencesOfString:@"v" withString:@"" options:NSCaseInsensitiveSearch range:NSMakeRange(0, MIN((NSUInteger)1, remote.length))] componentsSeparatedByString:@"."];
    NSArray<NSString *> *cParts = [[current stringByReplacingOccurrencesOfString:@"v" withString:@"" options:NSCaseInsensitiveSearch range:NSMakeRange(0, MIN((NSUInteger)1, current.length))] componentsSeparatedByString:@"."];
    NSUInteger count = MAX(rParts.count, cParts.count);
    for (NSUInteger i = 0; i < count; i++) {
        NSInteger rv = (i < rParts.count) ? rParts[i].integerValue : 0;
        NSInteger cv = (i < cParts.count) ? cParts[i].integerValue : 0;
        if (rv > cv) return YES;
        if (rv < cv) return NO;
    }
    return NO;
}

@end
