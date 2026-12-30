#![allow(dead_code)]
mod commands;
mod controller;
mod duml;
mod status;
mod usb;
use controller::MicController;
use commands::Extra;
use serde_json::json;
use status::ChannelMode::{Mono, Stereo};
use std::{
    ffi::{CString, c_char},
    sync::{Arc, Mutex, OnceLock},
};
struct App {
    link: Arc<MicController>,
    demo: bool,
    demo_extra: Mutex<[i8;6]>,
    demo_tone: Mutex<[u8;2]>,
    state: Mutex<(bool, String, [i32; 3], u64)>,
}
static APP: OnceLock<App> = OnceLock::new();
unsafe extern "C" {
    fn launch(html: *const c_char, test: bool) -> i32;
}
fn main() {
    let demo = std::env::args().any(|a| a == "--demo");
    let test = std::env::args().any(|a| a == "--smoke");
    let app = APP.get_or_init(|| App {
        link: Arc::new(MicController::new()),
        demo,
        demo_extra: Mutex::new([0,0,1,0,0,0]),
        demo_tone: Mutex::new([2,0]),
        state: Mutex::new((false, String::new(), [2, 6, 7], 0)),
    });
    if !demo {
        app.link.set_on_connection_change(move |_| {
            // A completed command or scan describes the previous USB session.
            let mut state = app.state.lock().unwrap();
            if !state.0 {
                state.1.clear();
            }
        });
    }
    let html = CString::new(include_str!(concat!(env!("OUT_DIR"), "/index.html"))).unwrap();
    let code = unsafe { launch(html.as_ptr(), test) };
    app.link.stop();
    if code != 0 {
        std::process::exit(code)
    }
}
#[unsafe(no_mangle)]
extern "C" fn change(i: i32) {
    let app = APP.get().unwrap();
    let mut state = app.state.lock().unwrap();
    if i == 9 && !state.0 {
        state.3 += 1;
        if app.demo {
            state.1 = "模拟检测完成".into();
            return;
        }
        state.0 = true;
        state.1 = "正在重新检测".into();
        let initial = app.link.status().last_push;
        std::thread::spawn(move || {
            for _ in 0..20 {
                std::thread::sleep(std::time::Duration::from_millis(100));
                if app.link.is_connected() && app.link.status().last_push.is_some_and(|t| Some(t) != initial) {
                    break;
                }
            }
            let mut state = app.state.lock().unwrap();
            let now = app.link.status().last_push;
            state.1 = if !app.link.is_connected() {
                "未检测到接收器"
            } else if now.is_some() && now != initial {
                "检测完成 · 已收到新状态"
            } else {
                "检测超时 · 未收到新状态"
            }.into();
            state.0 = false;
        });
        return;
    }
    if state.0 || !(0..=6).contains(&i) {
        return;
    }
    let action = [
        "−12 dB",
        "−6 dB",
        "0 dB",
        "+6 dB",
        "+12 dB",
        "Mono",
        "Stereo",
    ][i as usize];
    state.3 += 1;
    if app.demo {
        state.2[if i < 5 { 0 } else { 1 }] = i;
        state.1 = format!("模拟操作 · {action}");
        return;
    }
    if !app.link.is_connected() || app.link.status().rx_revision == 0 {
        return;
    }
    state.0 = true;
    state.1 = "等待 ACK 和回读".into();
    std::thread::spawn(move || {
        let result = match i {
            0..=4 => app.link.set_receiver_gain((i - 2) * 6),
            5 | 6 => app.link.set_channel(if i == 5 { Mono } else { Stereo }),
            _ => unreachable!("UI allows only gain and channel"),
        };
        let mut state = app.state.lock().unwrap();
        state.0 = false;
        state.1 = match result {
            Ok(()) => format!("设备已确认 · {action}"),
            Err(e) => e.to_string(),
        };
    });
}
#[unsafe(no_mangle)]
extern "C" fn change_extra(index: i32, value:i32) {
    let app=APP.get().unwrap();
    let Some(option) = usize::try_from(index).ok().and_then(|i|Extra::ALL.get(i)).copied() else {return;};
    let Ok(value)=i8::try_from(value) else{return;};
    if option.payload(value).is_none(){return;}
    let mut state=app.state.lock().unwrap();
    if state.0{return;}
    if app.demo {
        app.demo_extra.lock().unwrap()[index as usize]=value;
        state.3+=1;
        state.1=format!("模拟操作 · {}",option.name());
        return;
    }
    if !app.link.is_connected() || !option.supports(&app.link.status()) {return;}
    state.3+=1;state.0=true;state.1="等待 ACK 和回读".into();
    std::thread::spawn(move || {
        let result=app.link.set_extra(option,value);
        let mut state=app.state.lock().unwrap();
        state.0=false;
        state.1=match result{Ok(())=>format!("设备已确认 · {}",option.name()),Err(e)=>e.to_string()};
    });
}

#[unsafe(no_mangle)]
extern "C" fn change_tone(slot:i32, mode:i32) {
    if !matches!(slot,1|2)||!(0..=2).contains(&mode){return;}
    let app=APP.get().unwrap();
    let mut state=app.state.lock().unwrap();
    if state.0{return;}
    let name=["常规","饱满","明亮"][mode as usize];
    if app.demo {
        app.demo_tone.lock().unwrap()[(slot-1) as usize]=mode as u8;
        state.3+=1;state.1=format!("模拟操作 · TX {slot} 音色 {name}");
        return;
    }
    if !app.link.is_connected()||!commands::supports_voice_tone(&app.link.status(),slot){return;}
    state.3+=1;state.0=true;state.1="等待 ACK 和回读".into();
    std::thread::spawn(move || {
        let result=app.link.set_voice_tone(slot,mode as u8);
        let mut state=app.state.lock().unwrap();
        state.0=false;
        state.1=match result {Ok(())=>format!("设备已确认 · TX {slot} 音色 {name}"),Err(e)=>e.to_string()};
    });
}

fn suffix(value: Option<&str>) -> Option<&str> {
    let raw = value?.trim();
    if raw.len() < 6 || !raw.bytes().all(|c| c.is_ascii_alphanumeric()) {
        return None;
    }
    Some(&raw[raw.len()-6..])
}

#[unsafe(no_mangle)]
extern "C" fn usb_session(connect: bool) {
    let app = APP.get().unwrap();
    if app.demo || app.state.lock().unwrap().0 {
        return;
    }
    if connect {
        app.link.start();
    } else {
        app.link.stop();
    }
}

#[unsafe(no_mangle)]
extern "C" fn snapshot() -> *mut c_char {
    let app = APP.get().unwrap();
    let (busy, msg, settings, event) = app.state.lock().unwrap().clone();
    let s = app.link.status();
    let r = &s.receiver;
    let online = app.link.is_connected();
    // The web console consumes slots 0..6. The native sheet also needs each TX identity.
    let tx: Vec<_> = s
        .connected_transmitters()
        .iter()
        .map(|t| {
            json!([
                t.index, t.battery_level, t.is_charging, t.meter_level,
                t.estimated_percent(), t.noise_cancelling, t.identity.product_name,
                t.identity.firmware, t.identity.serial_number,
                suffix(t.identity.bluetooth_id.as_deref()), t.voice_tone(), online&&commands::supports_voice_tone(&s,t.index), online&&!busy&&commands::supports_voice_tone(&s,t.index)
            ])
        })
        .collect();
    let mut v = json!({"demo":app.demo,"busy":busy,"event":event,"msg":msg,"enabled":online&&!busy&&s.rx_revision>0,
 "label":if online{"RX 在线"}else{"未连接"},"product":r.identity.product_name,"fw":r.identity.firmware,"serial":r.identity.serial_number,"suffix":suffix(r.identity.bluetooth_id.as_deref()),"usb":r.attached_over_usb,"tx":tx,
 "nc":r.nc_switch(),"monitor":r.monitor_raw,"rxFlags":r.rx_options,"extra":Extra::ALL.map(|o|o.read(&s)),"extraSupported":Extra::ALL.map(|o|online&&o.supports(&s)),"extraReady":Extra::ALL.map(|o|online&&!busy&&o.supports(&s)),"rxBattery":r.battery_level,
 "selected":[r.gain_db.filter(|x|x%6==0&&x.abs()<=12).map(|x|x/6+2),match r.channel_mode{Some(Mono)=>Some(5),Some(Stereo)=>Some(6),_=>None},r.auto_power_off.map(|on|if on{8}else{7})]});
    if app.demo {
        let tone=*app.demo_tone.lock().unwrap();
        v = json!({"demo":true,"enabled":true,"busy":busy,"event":event,"msg":msg,"label":"模拟模式","product":"模拟 RX","fw":"DEMO","tx":[[1,5,false,34,40,true,"模拟 TX 1","DEMO",null,null,tone[0],true,!busy],[2,3,true,18,70,false,"模拟 TX 2","DEMO",null,null,tone[1],true,!busy]],"nc":"L","selected":settings,"extra":*app.demo_extra.lock().unwrap(),"extraSupported":[true,true,true,true,true,true],"extraReady":[!busy,!busy,!busy,!busy,!busy,!busy]});
    }
    CString::new(v.to_string()).unwrap().into_raw()
}
#[unsafe(no_mangle)]
unsafe extern "C" fn release_json(p: *mut c_char) {
    unsafe { drop(CString::from_raw(p)) }
}

#[cfg(test)]
mod tray_tests {
    use super::*;

    #[test]
    fn pairing_suffix_is_bounded_and_not_a_full_address() {
        assert_eq!(suffix(None), None);
        assert_eq!(suffix(Some("short")), None);
        assert_eq!(suffix(Some("prefixABC123")), Some("ABC123"));
        assert_eq!(suffix(Some("AB:CD:EF")), None);
    }
}
