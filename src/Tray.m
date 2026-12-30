// AppKit companion for the shared MicDeck snapshot. No independent USB session.
#import <ServiceManagement/ServiceManagement.h>
extern void usb_session(bool connect);
extern void change_extra(int option,int value);
extern void change_tone(int slot,int mode);

static NSColor *paleBlue(void) {
    return [NSColor.systemBlueColor blendedColorWithFraction:0.86 ofColor:NSColor.whiteColor];
}

// Strong text-bearing blue for segment selection; keep the device card tint pale.
static NSColor *segmentBlue(void) {
    return [NSColor.systemBlueColor blendedColorWithFraction:0.12 ofColor:NSColor.blackColor];
}

static NSView *surface(NSView *parent, NSRect frame, NSColor *color, CGFloat radius) {
    NSView *view=[[NSView alloc] initWithFrame:frame];
    view.wantsLayer=YES;
    view.layer.backgroundColor=color.CGColor;
    view.layer.cornerRadius=radius;
    [parent addSubview:view];
    return view;
}

@interface DeviceCard : NSButton
@property BOOL activeTab;
@end
@implementation DeviceCard
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,1,1) xRadius:9 yRadius:9];
    [(self.activeTab?paleBlue():[NSColor colorWithWhite:0.925 alpha:1]) setFill];
    [path fill];
    if(self.activeTab || self.highlighted){
        [NSColor.systemBlueColor setStroke];
        path.lineWidth=1.25;
        [path stroke];
    }
    NSArray *lines=[self.title componentsSeparatedByString:@"\n"];
    for(NSUInteger i=0;i<lines.count;i++){
        NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:i?12:13 weight:i?NSFontWeightMedium:NSFontWeightBold],
                              NSForegroundColorAttributeName:i?NSColor.darkGrayColor:NSColor.labelColor};
        NSSize size=[lines[i] sizeWithAttributes:attrs];
        [lines[i] drawAtPoint:NSMakePoint((NSWidth(self.bounds)-size.width)/2,i?30:9) withAttributes:attrs];
    }
}
@end

// Retain AppKit tracking, accessibility and keyboard input. macOS may otherwise
// replace selectedSegmentBezelColor with its inactive-window gray.
@interface BlueSegments : NSSegmentedControl
@end
@implementation BlueSegments
- (void)drawRect:(NSRect)dirty {
    CGFloat width=NSWidth(self.bounds)/self.segmentCount;
    NSRect track=NSInsetRect(self.bounds,0,2);
    [[NSColor colorWithWhite:0.925 alpha:1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:6 yRadius:6] fill];
    for(NSInteger i=0;i<self.segmentCount;i++){
        NSRect cell=NSMakeRect(width*i,2,width,NSHeight(track));
        BOOL selected=[self isSelectedForSegment:i];
        if(selected){
            [(self.enabled?segmentBlue():[segmentBlue() blendedColorWithFraction:0.55 ofColor:NSColor.whiteColor]) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:cell xRadius:5 yRadius:5] fill];
        }
        NSString *label=[self labelForSegment:i];
        NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold],
                              NSForegroundColorAttributeName:selected&&self.enabled?NSColor.whiteColor:(self.enabled?NSColor.labelColor:NSColor.darkGrayColor)};
        NSSize size=[label sizeWithAttributes:attrs];
        [label drawAtPoint:NSMakePoint(NSMidX(cell)-size.width/2,NSMidY(cell)-size.height/2) withAttributes:attrs];
    }
}
@end

@interface Tray : NSViewController
@property NSArray<NSButton *> *cards;
@property NSTextField *identity, *status;
@property NSSegmentedControl *gain, *channel;
@property NSButton *applyGain, *applyChannel;
@property NSArray<NSSwitch *> *extraSwitches;
@property NSStepper *monitorStepper;
@property NSButton *applyMonitor;
@property NSTextField *monitorValue;
@property NSInteger pendingMonitor;
@property NSInteger pendingTone;
@property NSSegmentedControl *tone;
@property NSButton *applyTone;
@property NSView *toneBox;
@property NSTextField *toneTitle, *toneStatus;
@property NSView *dot, *settingsBox;
@property NSArray<NSView *> *receiverLabels;
@property NSDictionary *state;
@property NSView *meter, *fill, *navigation;
@property NSTextField *heading, *sectionTitle;
@property NSArray<NSTextField *> *keys, *values, *options, *readings;
@property NSButton *more;

@property BOOL paused;
@property (weak) id host;
@property NSTextField *levelText;
@property NSInteger tab, pendingGain, pendingChannel;
@end

@implementation Tray
static NSTextField *caption(NSView *view, NSRect frame, CGFloat size, NSFontWeight weight) {
    NSTextField *field = [NSTextField labelWithString:@""];
    field.frame = frame;
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    [view addSubview:field];
    return field;
}
- (NSButton *)button:(NSString *)title frame:(NSRect)frame action:(SEL)action {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:action];
    b.frame=frame;
    b.bezelStyle=NSBezelStyleRounded;
    b.font=[NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    [self.view addSubview:b];
    return b;
}
- (NSSegmentedControl *)choices:(NSArray *)labels y:(CGFloat)y {
    NSSegmentedControl *control = [BlueSegments segmentedControlWithLabels:labels trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(stage:)];
    control.frame = NSMakeRect(19,y,234,29);
    control.segmentStyle=NSSegmentStyleSeparated;
    for(NSInteger i=0;i<control.segmentCount;i++)[control setWidth:230.0/control.segmentCount forSegment:i];
    control.selectedSegment = -1;
    control.selectedSegmentBezelColor = segmentBlue();
    [self.view addSubview:control];
    return control;
}
- (void)loadView {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,380,634)];
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = [NSColor colorWithWhite:0.968 alpha:1].CGColor;
    self.pendingGain = self.pendingChannel = -1;
    self.pendingMonitor=-999;
    self.pendingTone=-1;
    NSTextField *brand=caption(self.view,NSMakeRect(15,599,200,26),20,NSFontWeightBold);
    brand.stringValue=@"MicDeck";
    brand.textColor=NSColor.blackColor;
    self.dot=surface(self.view,NSMakeRect(16,585,8,8),NSColor.systemGrayColor,4);
    self.heading=caption(self.view,NSMakeRect(30,579,275,19),12,NSFontWeightMedium);
    self.heading.textColor=NSColor.darkGrayColor;
    self.more=[self button:@"…" frame:NSMakeRect(332,592,33,29) action:@selector(showMore:)];
    self.more.bezelStyle=NSBezelStyleCircular;
    self.more.image=[NSImage imageWithSystemSymbolName:@"ellipsis" accessibilityDescription:@"更多"];
    self.more.imagePosition=NSImageOnly;
    NSMutableArray *cards=[NSMutableArray array];
    for(NSInteger i=0;i<3;i++){
        DeviceCard *card=[DeviceCard buttonWithTitle:@"" target:self action:@selector(selectCard:)];
        card.bordered=NO;
        card.frame=NSMakeRect(13+120*i,518,114,56);
        card.tag=i;
        [self.view addSubview:card];
        [cards addObject:card];
    }
    self.cards=cards;
    self.identity=caption(self.view,NSMakeRect(15,485,350,24),15,NSFontWeightBold);
    surface(self.view,NSMakeRect(13,356,354,129),NSColor.whiteColor,10);
    self.settingsBox=surface(self.view,NSMakeRect(13,42,354,276),NSColor.whiteColor,10);
    for(int i=0;i<4;i++)surface(self.view,NSMakeRect(24,459-i*25,332,0.5),NSColor.separatorColor,0);
    NSMutableArray *keys=[NSMutableArray array], *values=[NSMutableArray array];
    for(int i=0;i<5;i++){
        CGFloat y=462-25*i;
        NSTextField *key=caption(self.view,NSMakeRect(24,y,103,20),12,NSFontWeightMedium);
        key.textColor=NSColor.darkGrayColor;
        NSTextField *value=caption(self.view,NSMakeRect(129,y,227,20),12,NSFontWeightSemibold);
        value.alignment=NSTextAlignmentRight;
        value.selectable=YES;
        [keys addObject:key];
        [values addObject:value];
    }
    self.keys=keys;
    self.values=values;
    self.levelText = caption(self.view,NSMakeRect(20,325,343,21),12,NSFontWeightSemibold);
    self.meter = [[NSView alloc] initWithFrame:NSMakeRect(21,310,338,7)];
    self.meter.wantsLayer=YES;
    self.meter.layer.backgroundColor=NSColor.lightGrayColor.CGColor;
    self.fill=[NSView new];
    self.fill.wantsLayer=YES;
    self.fill.layer.backgroundColor=NSColor.systemBlueColor.CGColor;
    [self.meter addSubview:self.fill];
    [self.view addSubview:self.meter];
    self.sectionTitle=caption(self.view,NSMakeRect(15,321,350,23),14,NSFontWeightBold);
    self.gain = [self choices:@[@"−12",@"−6",@"0",@"+6",@"+12"] y:269];
    self.channel = [self choices:@[@"Mono",@"Stereo"] y:224];
    self.applyGain = [self button:@"应用增益" frame:NSMakeRect(254,269,106,28) action:@selector(apply:)];
    self.applyChannel = [self button:@"应用声道" frame:NSMakeRect(254,224,106,28) action:@selector(apply:)];
    self.receiverLabels=@[
        caption(self.view,NSMakeRect(24,296,120,18),11,NSFontWeightMedium),
        caption(self.view,NSMakeRect(24,250,120,18),11,NSFontWeightMedium),
        surface(self.view,NSMakeRect(24,217,332,0.5),NSColor.separatorColor,0)
    ];
    ((NSTextField *)self.receiverLabels[0]).stringValue=@"增益";
    ((NSTextField *)self.receiverLabels[1]).stringValue=@"声道";
    NSMutableArray *options=[NSMutableArray array], *readings=[NSMutableArray array];
    for(int i=0;i<5;i++){
        NSTextField *field=caption(self.view,NSMakeRect(24,163-i*24,332,21),12,NSFontWeightMedium);
        field.textColor=NSColor.darkGrayColor;
        [options addObject:field];
        NSTextField *reading=caption(self.view,NSZeroRect,12,NSFontWeightMedium);
        reading.alignment=NSTextAlignmentRight;
        reading.textColor=NSColor.darkGrayColor;
        [readings addObject:reading];
    }
    self.options=options;
    self.readings=readings;
    NSMutableArray *extras=[NSMutableArray array];
    for(int index=1;index<=5;index++){
        NSSwitch *sw=[NSSwitch new];
        sw.target=self;sw.action=@selector(extraClick:);sw.tag=index;
        sw.frame=NSMakeRect(313,0,42,25);sw.hidden=YES;
        [sw setAccessibilityLabel:@[@"安全音轨",@"自动防爆音",@"TX 自动关机",@"关闭 TX 指示灯",@"TX 低切"][index-1]];
        [self.view addSubview:sw];[extras addObject:sw];
    }
    self.extraSwitches=extras;
    self.monitorStepper=[NSStepper new];
    self.monitorStepper.frame=NSMakeRect(267,0,20,25);
    self.monitorStepper.minValue=-12;self.monitorStepper.maxValue=12;
    self.monitorStepper.increment=1;self.monitorStepper.autorepeat=NO;self.monitorStepper.valueWraps=NO;
    self.monitorStepper.target=self;self.monitorStepper.action=@selector(stageMonitor:);
    [self.monitorStepper setAccessibilityLabel:@"监听增益"];
    self.monitorStepper.hidden=YES;[self.view addSubview:self.monitorStepper];
    self.monitorValue=caption(self.view,NSMakeRect(193,0,69,22),12,NSFontWeightMedium);
    self.monitorValue.alignment=NSTextAlignmentRight;self.monitorValue.hidden=YES;
    self.applyMonitor=[self button:@"应用" frame:NSMakeRect(289,0,69,25) action:@selector(applyMonitorClick:)];
    self.applyMonitor.hidden=YES;
    self.toneBox=surface(self.view,NSMakeRect(13,228,354,39),NSColor.whiteColor,10);
    self.toneTitle=caption(self.view,NSMakeRect(15,270,175,23),14,NSFontWeightBold);
    self.toneStatus=caption(self.view,NSMakeRect(185,270,180,23),12,NSFontWeightMedium);
    self.toneStatus.alignment=NSTextAlignmentRight;
    self.toneStatus.textColor=NSColor.darkGrayColor;
    self.tone=[self choices:@[@"常规",@"饱满",@"明亮"] y:232];
    self.tone.action=@selector(stageTone:);
    [self.tone setAccessibilityLabel:@"发射器音色预设"];
    self.applyTone=[self button:@"应用音色" frame:NSMakeRect(254,232,106,28) action:@selector(applyToneClick:)];
    self.status = caption(self.view,NSMakeRect(15,7,350,23),12,NSFontWeightRegular);
}
- (void)showMore:(NSButton *)sender {
    NSMenu *menu=[NSMenu new];
    menu.autoenablesItems=NO;
    BOOL demo=[self.state[@"demo"] boolValue];
    BOOL online=[self.state[@"label"] isEqual:@"RX 在线"];
    NSMenuItem *connection=[menu addItemWithTitle:online?@"断开 USB":@"重新连接 USB" action:@selector(connect:) keyEquivalent:@""];
    connection.target=self;
    connection.tag=online?0:1;
    connection.enabled=!demo && ![self.state[@"busy"] boolValue];
    NSMenuItem *autoUSB=[menu addItemWithTitle:@"USB 自动连接" action:@selector(toggleAuto:) keyEquivalent:@""];
    autoUSB.target=self;
    autoUSB.state=[NSUserDefaults.standardUserDefaults boolForKey:@"manualUSB"]?0:1;
    autoUSB.enabled=!demo;
    NSMenuItem *login=[menu addItemWithTitle:@"管理登录项…" action:@selector(openLoginSettings:) keyEquivalent:@""];
    login.target=self;
    login.enabled=!demo;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"导出脱敏诊断…" action:@selector(exportReport:) keyEquivalent:@""].target=self;
    [menu addItemWithTitle:@"打开控制台" action:@selector(openConsole:) keyEquivalent:@""].target=self.host;
    [menu addItemWithTitle:@"退出 MicDeck" action:@selector(quit:) keyEquivalent:@"q"].target=self.host;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,0) inView:sender];
}
- (void)connect:(NSMenuItem *)item {
    self.paused=!item.tag;
    self.pendingGain=self.pendingChannel=-1;
    self.pendingMonitor=-999;self.pendingTone=-1;
    usb_session(item.tag!=0);
}
- (void)toggleAuto:(NSMenuItem *)item {
    BOOL manual=item.state==NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:manual forKey:@"manualUSB"];
    if(!manual){ self.paused=NO; usb_session(true); }
    else if(![self.state[@"label"] isEqual:@"RX 在线"])usb_session(false);
}
- (void)openLoginSettings:(id)sender {
    if([self.state[@"demo"] boolValue])return;
    [SMAppService openSystemSettingsLoginItems];
}
- (NSData *)diagnosticData {
    NSDictionary *s=self.state;
    if(!s)return nil;
    // Explicit allowlist: never serialize the full snapshot or raw USB records.
    NSMutableArray *nodes=[NSMutableArray array];
    for(NSArray *t in s[@"tx"])[nodes addObject:@{@"index":t[0],@"battery":t[1],@"charging":t[2],@"model":t[6],@"firmware":t[7]}];
    NSDictionary *report=@{@"link":s[@"label"]?:NSNull.null,@"model":s[@"product"]?:NSNull.null,@"firmware":s[@"fw"]?:NSNull.null,@"selected":s[@"selected"]?:@[],@"tx":nodes};
    return [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
}
- (BOOL)copyReport {
    NSData *data=[self diagnosticData];
    if(!data)return NO;
    NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if(!json)return NO;
    [NSPasteboard.generalPasteboard clearContents];
    return [NSPasteboard.generalPasteboard setString:json forType:NSPasteboardTypeString];
}
- (void)exportReport:(id)sender {
    NSData *data=[self diagnosticData];
    if(!data)return;
    NSSavePanel *save=[NSSavePanel savePanel];
    save.nameFieldStringValue=@"MicDeck-diagnostics.json";
    if([save runModal]!=NSModalResponseOK)return;
    NSError *error=nil;
    if(![data writeToURL:save.URL options:NSDataWritingAtomic error:&error] && error)[[NSAlert alertWithError:error] runModal];
}
- (void)selectCard:(NSButton *)button {
    if(self.tab!=button.tag)self.pendingTone=-1;
    self.tab = button.tag;
    [self refresh:self.state];
}
- (void)stage:(NSSegmentedControl *)control {
    if(control==self.gain) self.pendingGain=control.selectedSegment;
    else self.pendingChannel=control.selectedSegment+5;
    [self refresh:self.state];
}
- (void)apply:(NSButton *)button {
    if(!button.enabled || ![self.state[@"enabled"] boolValue])return;
    NSInteger value = button==self.applyGain ? self.pendingGain : self.pendingChannel;
    if(button==self.applyGain) self.pendingGain=-1;
    else self.pendingChannel=-1;
    self.applyGain.enabled=self.applyChannel.enabled=NO;
    change((int)value);
}
- (void)stageTone:(NSSegmentedControl *)sender {
    if(!sender.enabled || self.tab<1 || self.tab>2)return;
    self.pendingTone=sender.selectedSegment;
    [self refresh:self.state];
}
- (void)applyToneClick:(NSButton *)sender {
    if(!sender.enabled||self.tab<1||self.tab>2||self.pendingTone<0||self.pendingTone>2)return;
    NSInteger pending=self.pendingTone;self.pendingTone=-1;sender.enabled=NO;
    change_tone((int)self.tab,(int)pending);
}
- (void)stageMonitor:(NSStepper *)sender {
    if(!sender.enabled)return;
    self.pendingMonitor=sender.integerValue;
    [self refresh:self.state];
}
- (void)applyMonitorClick:(NSButton *)sender {
    if(!sender.enabled || self.pendingMonitor < -12 || self.pendingMonitor > 12)return;
    NSInteger val=self.pendingMonitor;
    self.pendingMonitor=-999; sender.enabled=NO;
    change_extra(0,(int)val);
}
- (void)extraClick:(NSSwitch *)sender {
    if(!sender.enabled)return;
    sender.enabled=NO;
    change_extra((int)sender.tag,sender.state==NSControlStateValueOn?1:0);
}
static NSString *known(id value){
    return value && value!=NSNull.null ? [value description] : @"—";
}
- (void)refresh:(NSDictionary *)s {
    self.state=s;
    BOOL online=[s[@"demo"] boolValue] || [s[@"label"] isEqual:@"RX 在线"];
    if(online)self.paused=NO;
    if(!online){self.pendingGain=self.pendingChannel=-1;self.pendingMonitor=-999;self.pendingTone=-1;}
    BOOL ready=[s[@"enabled"] boolValue];
    NSArray *values=s[@"selected"];
    NSArray *tx=nil;
    for(NSInteger i=0;i<3;i++){
        NSButton *card=self.cards[i];
        ((DeviceCard *)card).activeTab=i==self.tab;
        card.needsDisplay=YES;
        if(i==0){
            card.title=[NSString stringWithFormat:@"接收器 RX\n%@",online?@"在线":@"离线"];
            continue;
        }
        NSArray *device=nil;
        for(NSArray *row in s[@"tx"])if([row[0] integerValue]==i)device=row;
        if(i==self.tab)tx=device;
        NSString *battery=device && device[4]!=NSNull.null?[NSString stringWithFormat:@"约 %@%%",device[4]]:@"—";
        card.title=[NSString stringWithFormat:@"发射器 %ld\n%@",(long)i,device?[device[2] isEqual:@YES]? [battery stringByAppendingString:@" · 充电"]:battery:@"离线"];
    }
    for(NSView *control in @[self.gain,self.channel,self.applyGain,self.applyChannel])control.hidden=self.tab!=0;
    if([values containsObject:@(self.pendingGain)])self.pendingGain=-1;
    if([values containsObject:@(self.pendingChannel)])self.pendingChannel=-1;
    NSInteger gain=values[0]==NSNull.null?-1:[values[0] integerValue];
    NSInteger mode=values[1]==NSNull.null?-1:[values[1] integerValue];
    self.gain.selectedSegment=self.pendingGain>=0?self.pendingGain:gain;
    self.channel.selectedSegment=self.pendingChannel>=0?self.pendingChannel-5:mode<0?-1:mode-5;
    self.gain.enabled=ready && gain>=0;
    self.channel.enabled=ready && mode>=0;
    self.applyGain.enabled=self.gain.enabled && self.pendingGain>=0;
    self.applyChannel.enabled=self.channel.enabled && self.pendingChannel>=0;
    self.applyGain.needsDisplay=self.applyChannel.needsDisplay=YES;
    self.gain.needsDisplay=self.channel.needsDisplay=YES;
    self.heading.stringValue=[s[@"demo"] boolValue]?@"模拟模式":online?@"USB 已连接":self.paused?@"已手动断开":@"USB 未连接";
    self.dot.layer.backgroundColor=(online?NSColor.systemGreenColor:NSColor.systemGrayColor).CGColor;
    BOOL receiver=self.tab==0;
    for(NSView *v in self.receiverLabels)v.hidden=!receiver;
    self.settingsBox.frame=NSMakeRect(13,42,354,receiver?276:156);
    for(NSView *v in @[self.toneBox,self.toneTitle,self.toneStatus,self.tone,self.applyTone])v.hidden=receiver;
    self.toneTitle.stringValue=[NSString stringWithFormat:@"音色预设 / TX %ld",(long)self.tab];
    BOOL toneKnown=tx.count>12&&[tx[10] isKindOfClass:NSNumber.class]&&[tx[10] integerValue]>=0&&[tx[10] integerValue]<=2;
    BOOL toneSupported=toneKnown&&[tx[11] boolValue];
    BOOL toneReady=toneSupported&&[tx[12] boolValue]&&ready;
    NSInteger currentTone=toneKnown?[tx[10] integerValue]:-1;
    if(!toneSupported||self.pendingTone==currentTone)self.pendingTone=-1;
    NSInteger shown=self.pendingTone>=0?self.pendingTone:currentTone;
    self.tone.selectedSegment=shown;
    self.tone.enabled=toneReady;
    self.applyTone.enabled=toneReady&&self.pendingTone>=0;
    self.tone.needsDisplay=YES;
    self.toneStatus.stringValue=!tx?@"设备离线":!toneKnown?@"未报告":self.pendingTone>=0?[NSString stringWithFormat:@"待应用 · %@",@[@"常规",@"饱满",@"明亮"][shown]]:toneSupported?[NSString stringWithFormat:@"当前 · %@",@[@"常规",@"饱满",@"明亮"][currentTone]]:@"当前连接暂不可调";
    self.identity.stringValue=receiver?@"接收器  /  RX":[NSString stringWithFormat:@"发射器  /  TX %ld",(long)self.tab];
    NSString *battery=tx && tx[1]!=NSNull.null?[NSString stringWithFormat:@"%@ / 7",tx[1]]:@"—";
    NSString *charge=tx && tx[2]!=NSNull.null?([tx[2] boolValue]?@"充电中":@"未充电"):@"—";
    NSArray *labels=@[@"型号",@"电量 / 充电",@"固件",@"序列号",@"配对地址后缀"];
    NSString *rxBattery=[s[@"rxBattery"] isKindOfClass:NSNumber.class] && [s[@"rxBattery"] intValue]>0?[NSString stringWithFormat:@"%@ / 7 · —", s[@"rxBattery"]]:@"—";
    NSArray *info=receiver?@[known(s[@"product"]),rxBattery,known(s[@"fw"]),known(s[@"serial"]),known(s[@"suffix"])]:
        @[known(tx[6]),[NSString stringWithFormat:@"%@  ·  %@",battery,charge],known(tx[7]),known(tx[8]),known(tx[9])];
    for(int i=0;i<5;i++){
        self.keys[i].stringValue=labels[i];
        self.values[i].stringValue=info[i];
    }
    self.meter.hidden=receiver || !tx || tx[3]==NSNull.null;
    self.levelText.hidden=receiver;
    self.levelText.stringValue=[NSString stringWithFormat:@"输入电平    RAW  %@",known(tx[3])];
    if(!self.meter.hidden)self.fill.frame=NSMakeRect(0,0,338*MIN(255,MAX(0,[tx[3] doubleValue]))/255.,7);
    self.sectionTitle.frame=NSMakeRect(15,receiver?321:201,350,23);
    self.sectionTitle.stringValue=receiver?@"设置   /   RX":@"设置   /   USB 全部发射器";
    NSString *nc=tx && tx[5]!=NSNull.null?([tx[5] boolValue]?@"开":@"关"):@"—";
    NSArray *settings=receiver?@[@"监听增益",@"安全音轨",@"自动防爆音（防削波）"]:@[@"低切",@"自适应增益 · 防削波",@"自适应增益 · 响度均衡",@"15 分钟自动关机（TX）",@"关闭指示灯"];
    NSArray *extra=[s[@"extra"] isKindOfClass:NSArray.class]?s[@"extra"]:@[];
    NSArray *supported=[s[@"extraSupported"] isKindOfClass:NSArray.class]?s[@"extraSupported"]:@[];
    NSArray *canEdit=[s[@"extraReady"] isKindOfClass:NSArray.class]?s[@"extraReady"]:@[];
    BOOL demo=[s[@"demo"] boolValue];
    BOOL mini2=[tx[6] isEqual:@"DJI Mic Mini 2"];
    BOOL targetOnline=receiver?online:tx!=nil;
    for(NSSwitch *sw in self.extraSwitches)sw.hidden=YES;
    self.monitorValue.hidden=self.monitorStepper.hidden=self.applyMonitor.hidden=YES;
    for(int i=0;i<5;i++){
        NSTextField *field=self.options[i];
        CGFloat y=receiver?193-38*i:173-25*i;
        NSTextField *reading=self.readings[i];
        field.frame=NSMakeRect(24,y,166,22);reading.frame=NSMakeRect(190,y,166,22);
        field.textColor=NSColor.darkGrayColor;
        field.toolTip=nil;
        reading.stringValue=@"";
        field.hidden=reading.hidden=receiver&&i==4;
        if(field.hidden){field.stringValue=@"";continue;}
        if(receiver && i==0){
            field.stringValue=@"降噪（硬件拨杆）";
            reading.stringValue=[NSString stringWithFormat:@"%@  ·  %@  /  %@",known(s[@"nc"]),gain<0?@"—":[NSString stringWithFormat:@"%ld dB",(long)(gain-2)*6],mode<0?@"—":mode==5?@"Mono":@"Stereo"];
            continue;
        }
        field.stringValue=settings[receiver?i-1:i];
        if(!targetOnline){reading.stringValue=@"设备离线";continue;}
        if(!receiver && (i==1 || i==2)){
            reading.stringValue=mini2||demo?@"不支持（Mini 2S 功能）":@"当前机型暂不可用";
            continue;
        }
        NSInteger opt=receiver?i-1:i==0?5:i==3?3:4;
        BOOL valid=opt>=0 && opt<extra.count && [extra[opt] isKindOfClass:NSNumber.class];
        BOOL allowed=valid && opt<supported.count && [supported[opt] boolValue];
        BOOL editable=allowed && opt<canEdit.count && [canEdit[opt] boolValue] && ready;
        if(!allowed){
            reading.stringValue=valid?@"当前连接暂不可调":@"未报告";
            if(opt==0){self.pendingMonitor=-999;}
            continue;
        }
        field.textColor=NSColor.labelColor;
        NSInteger current=[extra[opt] integerValue];
        if(opt==0){
            if(self.pendingMonitor==current)self.pendingMonitor=-999;
            NSInteger displayed=self.pendingMonitor>=-12&&self.pendingMonitor<=12?self.pendingMonitor:current;
            self.monitorValue.frame=NSMakeRect(193,y,69,22);
            self.monitorStepper.frame=NSMakeRect(267,y-2,20,25);
            self.applyMonitor.frame=NSMakeRect(289,y-2,69,25);
            self.monitorValue.stringValue=[NSString stringWithFormat:@"%+ld dB",(long)displayed];
            self.monitorStepper.integerValue=displayed;
            self.monitorStepper.enabled=editable;
            self.applyMonitor.enabled=editable && self.pendingMonitor!=-999;
            self.monitorValue.hidden=self.monitorStepper.hidden=self.applyMonitor.hidden=NO;
        }else{
            NSSwitch *sw=self.extraSwitches[opt-1];
            sw.frame=NSMakeRect(313,y-2,42,25);
            sw.state=current?NSControlStateValueOn:NSControlStateValueOff;
            sw.enabled=editable;sw.hidden=NO;
            reading.frame=NSMakeRect(241,y,62,22);
            reading.stringValue=current?@"开":@"关";
        }
    }
    if([s[@"msg"] length]) self.status.stringValue=s[@"msg"];
    else if(receiver) self.status.stringValue=online?@"接收器已连接":@"等待接收器连接";
    else self.status.stringValue=[NSString stringWithFormat:@"降噪 %@   ·   USB 设置影响全部发射器",nc];

}
@end

// MicDeck A mark. Use the same template in both states so macOS controls contrast.
static NSImage *waveIcon(void) {
    NSImage *icon = [NSImage imageWithSize:NSMakeSize(18,18) flipped:YES drawingHandler:^BOOL(NSRect rect){
        [NSColor.blackColor setFill];
        NSRectFill(NSMakeRect(3, 7, 2, 4.5));
        NSRectFill(NSMakeRect(6.5, 3, 2, 12));
        NSRectFill(NSMakeRect(10, 5.5, 2, 7.5));
        NSRectFill(NSMakeRect(13, 7.5, 2, 3));
        return YES;
    }];
    icon.template = YES;
    return icon;
}
