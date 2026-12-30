#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
extern char *snapshot(void);
extern void release_json(char *);
extern void change(int);
#import "Tray.m"
@interface Deck:NSObject<WKScriptMessageHandler,NSApplicationDelegate>
@property NSWindow *window;
@property WKWebView *web;
@property NSStatusItem *item;
@property Tray *tray;
@property NSPopover *panel;
@property NSString *last;
@property BOOL smoke;
@property int ticks;
@end
@implementation Deck
-(BOOL)applicationShouldHandleReopen:(NSApplication*)app hasVisibleWindows:(BOOL)visible { [self.window makeKeyAndOrderFront:nil]; return YES; }
-(void)show { [NSApp activateIgnoringOtherApps:YES]; [_window makeKeyAndOrderFront:nil]; }
-(void)togglePanel:(id)sender {
 if(_panel.shown){[_panel performClose:nil];return;}
 [_panel showRelativeToRect:_item.button.bounds ofView:_item.button preferredEdge:NSRectEdgeMinY];
}
-(void)openConsole:(id)sender { [_panel close]; [self show]; }
-(void)quit:(id)sender { [NSApp terminate:nil]; }
-(void)userContentController:(WKUserContentController*)c didReceiveScriptMessage:(WKScriptMessage*)m {
 if(!m.frameInfo.mainFrame)return;
 id body=m.body;
 if([body isEqual:@"detect"])change(9);
 else if([body isKindOfClass:NSNumber.class]) change([body intValue]);
 else if([body isKindOfClass:NSDictionary.class]){
    NSDictionary *command=body;
    NSNumber *slot=command[@"tone"], *mode=command[@"mode"];
    if([slot isKindOfClass:NSNumber.class]&&[mode isKindOfClass:NSNumber.class]&&slot.doubleValue==slot.intValue&&mode.doubleValue==mode.intValue&&slot.intValue>=1&&slot.intValue<=2&&mode.intValue>=0&&mode.intValue<=2){
       change_tone(slot.intValue,mode.intValue);return;
    }
    NSNumber *option=command[@"extra"], *value=command[@"value"];
    if([option isKindOfClass:NSNumber.class] && [value isKindOfClass:NSNumber.class] &&
       option.doubleValue==option.intValue && value.doubleValue==value.intValue &&
       option.intValue>=0 && option.intValue<=5 && value.intValue>=-12 && value.intValue<=12)
        change_extra(option.intValue,value.intValue);
 }else if([body isKindOfClass:NSString.class]){
    BOOL demo=[self.tray.state[@"demo"] boolValue];
    BOOL busy=[self.tray.state[@"busy"] boolValue];
    if([body isEqual:@"quit"]){[self quit:nil];return;}
    if([body isEqual:@"copyDiag"]){
       if(!demo&&[self.tray copyReport])[_web evaluateJavaScript:@"consoleNotice('已复制脱敏诊断信息')" completionHandler:nil];
       return;
    }
    if([body isEqual:@"exportDiag"]){if(!demo)[self.tray exportReport:nil];return;}
    if([body isEqual:@"loginSettings"]){if(!demo)[self.tray openLoginSettings:nil];return;}
    if(demo||busy)return;
    NSMenuItem *item=[NSMenuItem new];
    if([body isEqual:@"usbConnection"]){
        item.tag=[self.tray.state[@"label"] isEqual:@"RX 在线"]?0:1;
        [self.tray connect:item];
    }else if([body isEqual:@"autoUSB"]){
        item.state=[NSUserDefaults.standardUserDefaults boolForKey:@"manualUSB"]?0:1;
        [self.tray toggleAuto:item];
    }
 }
}
-(void)tick:(NSTimer*)timer {
 char *raw=snapshot();
 NSString *json=[NSString stringWithUTF8String:raw];
 release_json(raw);
 if(_smoke && ++_ticks>65){fprintf(stderr,"smoke timeout\n");[NSApp terminate:nil];return;}
 NSMutableDictionary *s=[NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:NSJSONReadingMutableContainers error:nil];
 if(!s)return;
 // Application preferences are shared by the native menu and the WebKit console,
 // even while the receiver is disconnected and no new status pushes arrive.
 s[@"appAutoUSB"]=@(![NSUserDefaults.standardUserDefaults boolForKey:@"manualUSB"]);
 s[@"appPaused"]=@(_tray.paused);
 NSData *renderData=[NSJSONSerialization dataWithJSONObject:s options:NSJSONWritingSortedKeys error:nil];
 if(!renderData)return;
 json=[[NSString alloc] initWithData:renderData encoding:NSUTF8StringEncoding];
 if([json isEqual:_last])return;
 NSArray *selected=s[@"selected"];

 if(![_item.button.toolTip isEqual:[@"MicDeck · " stringByAppendingString:s[@"label"]]]){
     _item.button.accessibilityLabel=[@"MicDeck · " stringByAppendingString:s[@"label"]];

     _item.button.toolTip=[@"MicDeck · " stringByAppendingString:s[@"label"]];
 }
 if([_tray.state[@"label"] isEqual:@"RX 在线"] && [s[@"label"] isEqual:@"未连接"] &&
    [NSUserDefaults.standardUserDefaults boolForKey:@"manualUSB"])usb_session(false);
 [_tray refresh:s];
 [_web evaluateJavaScript:[NSString stringWithFormat:@"render(%@)",json] completionHandler:^(id val,NSError *err){
 if(err)return;
 self.last=json;
 if(self.smoke){
 if(![s[@"demo"] boolValue]){
 if([s[@"label"] isEqual:@"RX 在线"] && [s[@"enabled"] boolValue]){
 if(self.tray.gain.selectedSegment!=[selected[0] intValue] || self.tray.channel.selectedSegment!=[selected[1] intValue]-5)self.ticks=66;
 if(!self.item.button.image.template || self.item.button.title.length || self.item.button.image.size.width!=18)self.ticks=66;
 for(NSArray *node in s[@"tx"]){
    NSInteger slot=[node[0] integerValue];
    if(slot<1||slot>2||node.count<13||![node[10] isKindOfClass:NSNumber.class])continue;
    [self.tray.cards[slot] performClick:nil];
    if(self.tray.tone.hidden||self.tray.tone.selectedSegment!=[node[10] integerValue]||self.tray.applyTone.enabled||self.tray.tone.enabled!=[node[12] boolValue])self.ticks=66;
 }
 [self.tray.cards[0] performClick:nil];
 NSLog(@"RX panel %@ / window %@",selected,val);
 NSData *diagnostic=[self.tray diagnosticData];
 NSDictionary *report=diagnostic?[NSJSONSerialization JSONObjectWithData:diagnostic options:0 error:nil]:nil;
 if(!report||![[NSSet setWithArray:report.allKeys] isEqual:[NSSet setWithArray:@[@"link",@"model",@"firmware",@"selected",@"tx"]]])self.ticks=66;
 if(report)for(NSDictionary *node in report[@"tx"]){if(![[NSSet setWithArray:node.allKeys] isEqual:[NSSet setWithArray:@[@"index",@"battery",@"charging",@"model",@"firmware"]]])self.ticks=66;}
 self.smoke=NO;
 [self.web evaluateJavaScript:@"(()=>{const s=state.snap;if(!s?.connected||!document.querySelector('#rxSettings')||!document.querySelector('#txSettings'))return false;for(const b of document.querySelectorAll('[data-extra-switch]')){const i=Number(b.dataset.extraSwitch),v=s.extra?.[i];if(v===0||v===1){if(b.getAttribute('aria-checked')!==String(!!v))return false;if(b.disabled===!!s.extraReady?.[i])return false;}}for(const card of document.querySelectorAll('[data-tx]')){const n=s.tx.find(t=>t[0]===Number(card.dataset.tx));if(n&&Number.isInteger(n[10])){const mode=card.querySelector('[data-tone].is-on');if(!mode||Number(mode.dataset.tone)!==n[10]||!card.querySelector('[data-apply-tone]').disabled)return false;}}return !document.querySelector('#autoOffSwitch')&&!document.querySelector('#externalStatus')&&document.querySelector('#txAutoSettings')!==null&&document.querySelectorAll('[data-extra-switch=\"3\"]').length===1&&document.querySelector('#devSuffix')!==null})()" completionHandler:^(id r,NSError *error){
   if(error||![r boolValue])self.ticks=66;
   NSLog(@"real console + native readonly parity %@",self.ticks>65?@"FAIL":@"PASS");
   [NSApp terminate:nil];
 }];
 return;
 }
 if(![s[@"label"] isEqual:@"未连接"] || !self.window.visible || !self.item.visible) {self.ticks=66;[NSApp terminate:nil];return;}
 if(self.tray.gain.enabled||self.tray.channel.enabled){self.ticks=66;[NSApp terminate:nil];return;}
 [self.window performClose:nil];
 self.smoke=NO;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
 if(self.window.visible || !self.item.visible) self.ticks=66;
 [self openConsole:nil];
 if(!self.window.visible) self.ticks=66;
 NSLog(@"offline lifecycle %@",self.ticks>65?@"FAIL":@"PASS");
 [self quit:nil];
 });
 return;
 }
 NSLog(@"MicDeck smoke %@ / %@",self.item.button.title,val);
 if([s[@"demo"] boolValue]&&[selected[0] intValue]==2){
 change(7);change(8);
 char *unchanged=snapshot();NSDictionary *afterRejected=[NSJSONSerialization JSONObjectWithData:[[NSString stringWithUTF8String:unchanged] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];release_json(unchanged);
 if(![afterRejected[@"event"] isEqual:s[@"event"]]||![afterRejected[@"selected"] isEqual:selected])self.ticks=66;
 [self.item.button performClick:nil];
 if(!self.panel.shown || self.item.button.image.size.width!=18 || self.item.button.title.length)self.ticks=66;
 [self.tray.cards[1] performClick:nil];
 if(self.tray.meter.hidden || !self.tray.gain.hidden)self.ticks=66;
 [self.tray.cards[2] performClick:nil];
 if(![self.tray.identity.stringValue containsString:@"TX 2"] || ![self.tray.values[0].stringValue isEqual:@"模拟 TX 2"])self.ticks=66;
 NSMutableDictionary *fixture=[s mutableCopy];
 for(int mask=0;mask<4;mask++){
     NSMutableArray *active=[NSMutableArray array];
     for(NSArray *row in s[@"tx"])if(mask&(1<<([row[0] intValue]-1)))[active addObject:row];
     fixture[@"tx"]=active;
     [self.tray refresh:fixture];
     for(int slot=1;slot<=2;slot++){
         [self.tray.cards[slot] performClick:nil];
         BOOL present=mask&(1<<(slot-1));
         if(self.tray.meter.hidden==present || ![self.tray.values[0].stringValue isEqual:present?s[@"tx"][slot-1][6]:@"—"])self.ticks=66;
     }
 }
 [self.tray refresh:s];
 [self.tray.cards[0] performClick:nil];
 self.tray.gain.selectedSegment=3;
 [self.tray stage:self.tray.gain];
 if(!self.tray.applyGain.enabled || self.tray.pendingGain!=3)self.ticks=66;
 [self.web evaluateJavaScript:@"const ack={event:41,msg:'设备已确认 · 0 dB'};notify(ack);if(els.notice.hidden)throw Error();els.noticeAction.click();notify(ack);if(!els.notice.hidden)throw Error();notify({...ack,event:42});if(els.notice.hidden)throw Error();notify({event:43,msg:'回读失败'});els.noticeAction.click();notify({event:43,msg:'回读失败'});if(!els.notice.hidden)throw Error();selectGain(6);selectChannel(0);render({demo:true,selected:[2,6,7],enabled:true,tx:[],label:'模拟模式'});if(writes!==0||!state.dirtyChannel||!state.dirtyGain)throw Error();els.applyGain.click();els.applyGain.click()" completionHandler:nil];return;}
 if([selected[0] intValue]==3&&[selected[1] intValue]==6){
 if(self.tray.pendingGain!=-1 || self.tray.gain.selectedSegment!=3)self.ticks=66;
 if(![val hasSuffix:@" / 1"])self.ticks=66;
 [self.web evaluateJavaScript:@"els.applyChannel.click();els.applyChannel.click()" completionHandler:nil];return;}
 if([selected[1] intValue]==5){
 if(![val hasSuffix:@" / 2"])self.ticks=66;
 if(self.tray.channel.selectedSegment!=0)self.ticks=66;
 }

 // Demo-only extra controls: exercise selection/application and immediate switches.
 NSDictionary *(^current)(void)=^NSDictionary *{
   char *raw=snapshot();NSData *data=[[NSString stringWithUTF8String:raw] dataUsingEncoding:NSUTF8StringEncoding];release_json(raw);
   return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
 };
 [self.tray refresh:current()];
 [self.tray.cards[0] performClick:nil];
 if(!self.tray.options[4].hidden || !self.tray.readings[4].hidden || self.tray.receiverLabels.count!=3 || [self.tray.status.stringValue containsString:@"待实测"])self.ticks=66;
 if(self.tray.monitorStepper.hidden||self.tray.applyMonitor.enabled)self.ticks=66;
 self.tray.monitorStepper.integerValue=1;
 [self.tray stageMonitor:self.tray.monitorStepper];
 if(!self.tray.applyMonitor.enabled||[current()[@"extra"][0] intValue]!=0)self.ticks=66;
 [self.tray.applyMonitor performClick:nil];
 if([current()[@"extra"][0] intValue]!=1)self.ticks=66;
 [self.tray refresh:current()];
 self.tray.monitorStepper.integerValue=0;
 [self.tray stageMonitor:self.tray.monitorStepper];
 [self.tray.applyMonitor performClick:nil];
 if([current()[@"extra"][0] intValue]!=0)self.ticks=66;
 for(int opt=1;opt<=5;opt++){
   [self.tray refresh:current()];
   [self.tray.cards[opt>=3?1:0] performClick:nil];
   NSSwitch *sw=self.tray.extraSwitches[opt-1];
   if(sw.hidden||!sw.enabled){self.ticks=66;continue;}
   int original=[current()[@"extra"][opt] intValue];
   sw.state=original?NSControlStateValueOff:NSControlStateValueOn;
   [self.tray extraClick:sw];
   if([current()[@"extra"][opt] intValue]==original)self.ticks=66;
   [self.tray refresh:current()];
   sw.state=original?NSControlStateValueOn:NSControlStateValueOff;
   [self.tray extraClick:sw];
   if([current()[@"extra"][opt] intValue]!=original)self.ticks=66;
 }
 for(int slot=1;slot<=2;slot++){
    [self.tray refresh:current()];
    [self.tray.cards[slot] performClick:nil];
    NSArray *before=current()[@"tx"];
    int original=[before[slot-1][10] intValue], other=[before[2-slot][10] intValue];
    int target=(original+1)%3;
    if(self.tray.tone.hidden||!self.tray.tone.enabled||self.tray.tone.selectedSegment!=original||self.tray.applyTone.enabled)self.ticks=66;
    self.tray.tone.selectedSegment=target;[self.tray stageTone:self.tray.tone];
    if(!self.tray.applyTone.enabled||[current()[@"tx"][slot-1][10] intValue]!=original)self.ticks=66;
    [self.tray.applyTone performClick:nil];
    if([current()[@"tx"][slot-1][10] intValue]!=target||[current()[@"tx"][2-slot][10] intValue]!=other)self.ticks=66;
    [self.tray refresh:current()];
    self.tray.tone.selectedSegment=original;[self.tray stageTone:self.tray.tone];
    [self.tray.applyTone performClick:nil];
    if([current()[@"tx"][slot-1][10] intValue]!=original)self.ticks=66;
 }
 [self.tray refresh:current()];
 [self.tray.cards[1] performClick:nil];
 if(![self.tray.readings[1].stringValue containsString:@"不支持"]||![self.tray.readings[2].stringValue containsString:@"不支持"])self.ticks=66;
 // The simulated device remains active while real WebKit controls exercise the
 // same typed bridge. Prevent repeated smoke phases while waiting for messages.
 self.smoke=NO;
 NSString *parity=@"const sleep=ms=>new Promise(r=>setTimeout(r,ms));"
 "const check=(ok,msg)=>{if(!ok)throw new Error(msg)};"
 "const waitFor=async(f)=>{for(let i=0;i<40;i++){if(f())return;await sleep(100)}throw new Error('state timeout')};"
 "await waitFor(()=>state.snap?.demo&&!state.busy&&state.snap.extra?.[0]===0);"
 "check(!document.querySelector('#autoOffSwitch')&&!document.querySelector('#externalStatus')&&!document.body.textContent.includes('15 分钟自动关机（RX）'),'removed RX-only settings');"
 "check(document.querySelector('#loginSettings').tagName==='BUTTON'&&document.querySelector('#loginSettings').disabled&&!document.querySelector('#loginStart'),'manual login item');"
 "check(document.querySelector('.panel-channel').classList.contains('cut-br'),'card cut');"
 "check(!document.querySelector('.panel-channel').classList.contains('cut-bl'),'card direction');"
 "const initial=state.snap.extra.slice();const monitor=document.querySelector('#monitorGain');const apply=document.querySelector('#applyMonitor');"
 "const start=extraWrites;monitor.value='1';monitor.dispatchEvent(new Event('input'));"
 "check(extraWrites===start&&!apply.disabled,'monitor select before apply');apply.click();"
 "await waitFor(()=>state.snap.extra[0]===1&&!state.busy);monitor.value='0';monitor.dispatchEvent(new Event('input'));apply.click();"
 "await waitFor(()=>state.snap.extra[0]===initial[0]&&!state.busy);"
 "for(let i=1;i<=5;i++){let b=document.querySelector('[data-extra-switch=\"'+i+'\"]');check(b&&!b.disabled,'enabled '+i);b.click();"
 "await waitFor(()=>state.snap.extra[i]===1-initial[i]&&!state.busy);"
 "check([...document.querySelectorAll('[data-extra-switch=\"'+i+'\"]')].every(e=>e.getAttribute('aria-checked')===String(!!(1-initial[i]))),'mirrored '+i);b.click();"
 "await waitFor(()=>state.snap.extra[i]===initial[i]&&!state.busy);}"
 "check(document.querySelectorAll('.tx-model-state')[0].textContent.includes('不支持'),'unsupported');"
 "check(document.querySelectorAll('[data-extra-switch=\"3\"]').length===1&&document.querySelector('#txAutoSettings')!==null,'TX single control');"
 "for(const slot of [1,2]){const before=state.snap.tx.find(t=>t[0]===slot)[10],other=state.snap.tx.find(t=>t[0]!==slot)[10];const card=document.querySelector('[data-tx=\"'+slot+'\"]'),apply=card.querySelector('[data-apply-tone]');"
 "const target=(before+1)%3;check(apply.disabled,'no pending tone');card.querySelector('[data-tone=\"'+target+'\"]').click();check(!apply.disabled&&state.snap.tx.find(t=>t[0]===slot)[10]===before,'tone requires apply');apply.click();"
 "await waitFor(()=>!state.busy&&state.snap.tx.find(t=>t[0]===slot)[10]===target);check(state.snap.tx.find(t=>t[0]!==slot)[10]===other,'other slot unchanged');"
 "card.querySelector('[data-tone=\"'+before+'\"]').click();apply.click();await waitFor(()=>!state.busy&&state.snap.tx.find(t=>t[0]===slot)[10]===before);}return true;";
 [self.web callAsyncJavaScript:parity arguments:@{} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r,NSError *error){
   if(error||![r boolValue]){self.ticks=66;NSLog(@"console parity failed: %@",error.localizedDescription);}
   NSLog(@"native + console extra and per-TX tone parity %@",self.ticks>65?@"FAIL":@"PASS");
   [NSApp terminate:nil];
 }];
 }
 }];
}
-(NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication*)app{
 [app stop:nil];
 // Wake the event loop when quit originates in a timer or WebKit callback.
 [app postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:YES];
 return NSTerminateCancel;
}
@end
int launch(const char *html,bool smoke){
 @autoreleasepool {
 [NSApplication sharedApplication];
 [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
 Deck *d=[Deck new]; NSApp.delegate=d;d.smoke=smoke;
 d.item=[[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
 d.item.button.image=waveIcon();
 d.item.button.target=d;
 d.item.button.action=@selector(togglePanel:);
 d.tray=[Tray new];
 d.tray.host=d;
 [d.tray view];
 if(smoke || ![NSUserDefaults.standardUserDefaults boolForKey:@"manualUSB"])usb_session(true);
 d.panel=[NSPopover new];
 d.panel.behavior=NSPopoverBehaviorTransient;
 d.panel.contentViewController=d.tray;
 d.panel.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
 WKWebViewConfiguration *cfg=[WKWebViewConfiguration new];
 [cfg.userContentController addScriptMessageHandler:d name:@"deck"];
 d.web=[[WKWebView alloc]initWithFrame:NSMakeRect(0,0,1180,760) configuration:cfg];
 d.window=[[NSWindow alloc]initWithContentRect:d.web.frame styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
 d.window.releasedWhenClosed=NO;d.window.title=@"MicDeck";d.window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
 d.window.contentView=d.web;d.window.minSize=NSMakeSize(780,560);[d.window center];
 [d.web loadHTMLString:[NSString stringWithUTF8String:html] baseURL:nil];
 [d show];
 [NSTimer scheduledTimerWithTimeInterval:.15 target:d selector:@selector(tick:) userInfo:nil repeats:YES];
 [NSApp run];
 return d.ticks>65?1:0;
 }
}
