#import <Cocoa/Cocoa.h>

// MARK: - Helpers

static NSColor *WHDColor(int r, int g, int b) {
    return [NSColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1.0];
}

static NSFont *WHDFont(CGFloat size) {
    NSFont *font = [NSFont fontWithName:@"Monaco" size:size];
    if (!font) {
        font = [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
    }
    return font;
}

static NSShadow *WHDTextShadow(void) {
    static NSShadow *shadow = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shadow = [[NSShadow alloc] init];
        shadow.shadowColor = [NSColor blackColor];
        shadow.shadowOffset = NSMakeSize(1, -1);
        shadow.shadowBlurRadius = 0;
    });
    return shadow;
}

static void ApplyHardShadow(NSTextField *field) {
    NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
    para.alignment = field.alignment;

    NSDictionary *attrs = @{
        NSFontAttributeName : field.font ?: WHDFont(13),
        NSForegroundColorAttributeName : field.textColor ?: [NSColor whiteColor],
        NSParagraphStyleAttributeName : para,
        NSShadowAttributeName : WHDTextShadow(),
    };
    field.attributedStringValue = [[NSAttributedString alloc] initWithString:field.stringValue
                                                                  attributes:attrs];
}

static NSTextField *MakeLabel(NSString *text, CGFloat fontSize, NSColor *color,
                              NSTextAlignment alignment, NSRect frame) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = WHDFont(fontSize);
    label.textColor = color;
    label.alignment = alignment;
    label.frame = frame;
    label.autoresizingMask = NSViewWidthSizable;
    ApplyHardShadow(label);
    return label;
}

// MARK: - OptionRow

@interface OptionRow : NSView
@property (nonatomic, assign) BOOL isOn;
@property (nonatomic, copy) void (^onToggle)(OptionRow *row);
- (instancetype)initWithLabel:(NSString *)label;
- (void)updateAppearance;
@end

@implementation OptionRow {
    NSImageView *_checkbox;
    NSTextField *_labelText;
}

- (instancetype)initWithLabel:(NSString *)label {
    self = [super initWithFrame:NSMakeRect(0, 0, 256, 28)];
    if (self) {
        _isOn = NO;

        _checkbox = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 4, 18, 18)];
        _checkbox.imageScaling = NSImageScaleProportionallyUpOrDown;
        [self addSubview:_checkbox];

        _labelText = [NSTextField labelWithString:label];
        _labelText.frame = NSMakeRect(26, 5, 224, 18);
        _labelText.font = WHDFont(13);
        [self addSubview:_labelText];

        [self updateAppearance];
    }
    return self;
}

- (void)setIsOn:(BOOL)isOn {
    _isOn = isOn;
    [self updateAppearance];
}

- (void)updateAppearance {
    NSString *symbol = _isOn ? @"checkmark.square.fill" : @"square.fill";
    NSString *desc = _isOn ? @"on" : @"off";
    _checkbox.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:desc];
    _checkbox.contentTintColor = WHDColor(0xAA, 0xAA, 0xAA);
    _labelText.textColor = [NSColor whiteColor];
    ApplyHardShadow(_labelText);
}

- (void)mouseDown:(NSEvent *)event {
    (void)event;
    self.isOn = !self.isOn;
    if (self.onToggle) {
        self.onToggle(self);
    }
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}

@end

// MARK: - LauncherWindowController

static NSString *const kPrefWindowMode = @"WindowMode";
static NSString *const kPrefStretch    = @"Stretch";
static NSString *const kPrefShowFPS    = @"ShowFPS";
static NSString *const kPrefCRT        = @"CRT";

@interface LauncherWindowController : NSWindowController <NSWindowDelegate>
@end

@implementation LauncherWindowController {
    NSMutableArray<OptionRow *> *_rows;
    NSButton *_startButton;
    NSTextField *_errorLabel;
    BOOL _launching;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 320, 400)
                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    window.title = @"Hurrican";
    window.movableByWindowBackground = YES;
    window.backgroundColor = WHDColor(0x40, 0x5B, 0x81);

    self = [super initWithWindow:window];
    if (self) {
        _rows = [NSMutableArray array];
        _launching = NO;
        window.delegate = self;
        [self setupUI];
        [self loadPreferences];
        [window center];
    }
    return self;
}

- (void)setupUI {
    NSView *contentView = self.window.contentView;
    if (!contentView) {
        return;
    }

    // Border
    NSView *borderView = [[NSView alloc] initWithFrame:contentView.bounds];
    borderView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    borderView.wantsLayer = YES;
    borderView.layer.borderColor = WHDColor(0xAA, 0xAA, 0xAA).CGColor;
    borderView.layer.borderWidth = 5.0;
    [contentView addSubview:borderView];

    // Title & Credits
    [contentView addSubview:MakeLabel(@"Hurrican", 24, [NSColor whiteColor],
                                      NSTextAlignmentCenter, NSMakeRect(0, 350, 320, 34))];
    [contentView addSubview:MakeLabel(@"© 1997 Winterworks", 14, [NSColor whiteColor],
                                      NSTextAlignmentCenter, NSMakeRect(0, 320, 320, 16))];
    [contentView addSubview:MakeLabel(@"macOS version by @mmoroca & Leo.AI 2026", 10, [NSColor whiteColor],
                                      NSTextAlignmentCenter, NSMakeRect(0, 300, 320, 16))];
    [contentView addSubview:MakeLabel(@"Press '⌘Q' to quit", 14, [NSColor whiteColor],
                                      NSTextAlignmentCenter, NSMakeRect(0, 265, 320, 20))];

    // Options
    NSArray<NSString *> *optionLabels = @[
        @"Run in a window",
        @"Run fullscreen stretched",
        @"Show the current FPS",
        @"Simulate CRT effects",
    ];

    CGFloat y = 225.0;
    for (NSUInteger i = 0; i < optionLabels.count; i++) {
        OptionRow *row = [[OptionRow alloc] initWithLabel:optionLabels[i]];
        row.frame = NSMakeRect(32, y, 256, 28);
        __weak typeof(self) weakSelf = self;
        row.onToggle = ^(OptionRow *toggled) {
            [weakSelf handleRowToggle:toggled index:i];
        };
        [contentView addSubview:row];
        [_rows addObject:row];
        y -= 34.0;
    }

    // LAUNCH button
    _startButton = [NSButton buttonWithTitle:@"LAUNCH" target:self action:@selector(startGame:)];
    _startButton.frame = NSMakeRect(80, 60, 160, 40);
    _startButton.bezelColor = WHDColor(0xAA, 0xAA, 0xAA);
    _startButton.attributedTitle = [[NSAttributedString alloc]
        initWithString:@"LAUNCH"
            attributes:@{
                NSForegroundColorAttributeName : [NSColor whiteColor],
                NSFontAttributeName : WHDFont(16),
                NSShadowAttributeName : WHDTextShadow(),
            }];
    _startButton.keyEquivalent = @"\r";
    [contentView addSubview:_startButton];

    // Error label
    _errorLabel = [NSTextField labelWithString:@""];
    _errorLabel.font = WHDFont(10);
    _errorLabel.textColor = [NSColor colorWithRed:1.0 green:0.75 blue:0.75 alpha:1.0];
    _errorLabel.alignment = NSTextAlignmentCenter;
    _errorLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _errorLabel.frame = NSMakeRect(12, 22, 296, 28);
    _errorLabel.autoresizingMask = NSViewWidthSizable;
    [contentView addSubview:_errorLabel];
}

- (void)handleRowToggle:(OptionRow *)row index:(NSUInteger)index {
    // Window mode (-W) and stretched fullscreen (-S) are mutually exclusive in Hurrican
    if (index == 0 && row.isOn && _rows.count > 1) {
        _rows[1].isOn = NO;
    } else if (index == 1 && row.isOn && _rows.count > 0) {
        _rows[0].isOn = NO;
    }
    [self savePreferences];
}

- (void)loadPreferences {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL windowMode = [defaults boolForKey:kPrefWindowMode];
    BOOL stretch = [defaults boolForKey:kPrefStretch];
    if (windowMode && stretch) {
        stretch = NO;
    }
    _rows[0].isOn = windowMode;
    _rows[1].isOn = stretch;
    _rows[2].isOn = [defaults boolForKey:kPrefShowFPS];
    _rows[3].isOn = [defaults boolForKey:kPrefCRT];
}

- (void)savePreferences {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:_rows[0].isOn forKey:kPrefWindowMode];
    [defaults setBool:_rows[1].isOn forKey:kPrefStretch];
    [defaults setBool:_rows[2].isOn forKey:kPrefShowFPS];
    [defaults setBool:_rows[3].isOn forKey:kPrefCRT];
}

- (NSString *)ensureLogDirectory {
    NSString *home = NSHomeDirectory();
    NSString *logDir = [home stringByAppendingPathComponent:@"Library/Logs/Hurrican"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *err = nil;
    if ([fm createDirectoryAtPath:logDir withIntermediateDirectories:YES attributes:nil error:&err]) {
        return logDir;
    }
    return NSTemporaryDirectory();
}

- (void)startGame:(id)sender {
    (void)sender;
    if (_launching) {
        return;
    }
    [self savePreferences];

    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    NSString *binaryPath = [bundlePath stringByAppendingPathComponent:@"Contents/MacOS/hurrican"];
    NSString *resDir = [bundlePath stringByAppendingPathComponent:@"Contents/Resources"];

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:binaryPath]) {
        _errorLabel.stringValue = @"Binary not found in app bundle.";
        return;
    }

    // Pass read-only bundle Resources via -PD so Hurrican never writes inside Hurrican.app
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObjects:@"-PD", resDir, nil];
    if (_rows[0].isOn) [args addObject:@"-W"];
    if (_rows[1].isOn) [args addObject:@"-S"];
    if (_rows[2].isOn) [args addObject:@"-F"];
    if (_rows[3].isOn) [args addObject:@"-C"];

    NSString *logDir = [self ensureLogDirectory];
    NSString *stderrPath = [logDir stringByAppendingPathComponent:@"launcher_stderr.log"];
    [fm createFileAtPath:stderrPath contents:[NSData data] attributes:nil];
    NSFileHandle *stderrHandle = [NSFileHandle fileHandleForWritingAtPath:stderrPath];

    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:binaryPath];
    task.arguments = args;
    task.currentDirectoryURL = [NSURL fileURLWithPath:logDir];
    task.environment = [[NSProcessInfo processInfo] environment];
    if (stderrHandle) {
        task.standardError = stderrHandle;
    }

    _launching = YES;
    _startButton.enabled = NO;
    _errorLabel.stringValue = @"";

    NSError *launchError = nil;
    if (![task launchAndReturnError:&launchError]) {
        _launching = NO;
        _startButton.enabled = YES;
        [stderrHandle closeFile];
        _errorLabel.stringValue = [NSString stringWithFormat:@"Launch error: %@",
                                                             launchError.localizedDescription];
        return;
    }
    [stderrHandle closeFile];

    // Wait briefly to detect immediate startup failures (e.g. OpenGL or missing data)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!task.isRunning && task.terminationStatus != 0) {
            self->_launching = NO;
            self->_startButton.enabled = YES;
            NSString *details = [NSString stringWithContentsOfFile:stderrPath
                                                          encoding:NSUTF8StringEncoding
                                                             error:nil];
            details = [details stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString *msg = (details.length > 0)
                                ? details
                                : [NSString stringWithFormat:@"Hurrican exited with code %d.",
                                                             task.terminationStatus];
            self->_errorLabel.stringValue = [NSString stringWithFormat:@"Exit code %d", task.terminationStatus];

            NSAlert *alert = [[NSAlert alloc] init];
            alert.alertStyle = NSAlertStyleCritical;
            alert.messageText = @"Hurrican failed to start";
            alert.informativeText = msg;
            [alert addButtonWithTitle:@"OK"];
            [alert runModal];
        } else {
            [NSApp terminate:nil];
        }
    });
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    (void)sender;
    [NSApp terminate:nil];
    return YES;
}

@end

// MARK: - AppDelegate

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) LauncherWindowController *windowController;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;

    NSMenu *mainMenu = [[NSMenu alloc] init];
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:appMenuItem];

    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"Quit Hurrican"
                       action:@selector(terminate:)
                keyEquivalent:@"q"];
    appMenuItem.submenu = appMenu;
    NSApp.mainMenu = mainMenu;

    self.windowController = [[LauncherWindowController alloc] init];
    [self.windowController showWindow:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return YES;
}

@end

// MARK: - Entry Point

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
