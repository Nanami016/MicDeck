//! MicDeck modifications 2026-12-30. Based on Lavdeck, Copyright 2026 piedol, GPL-3.0-or-later.
//! The only requests this library can send to the receiver, and the capability reply.
//!
//! Each command was traced in DJI's code and verified on hardware (see `docs/PROTOCOL.md`). There
//! is intentionally no API for sending arbitrary frames: firmware-upgrade and reboot commands must
//! stay unreachable.

use std::collections::BTreeMap;
use std::ops::RangeInclusive;

use crate::duml::{ADDRESS_APP, ADDRESS_RECEIVER, DumlFrame};
use crate::status::ChannelMode;
use crate::status::decoder::u32_le;

/// Six options verified on the DJI Mic Mini 2 mobile RX 02.03.17.00.
/// Protocol table: DJIMicTray 474f3f5 (dji-mic-mo, BSD-2-Clause); see notices.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Extra { Monitor, Safety, Clipping, TxAuto, TxLed, TxLowCut }
impl Extra {
    pub const ALL: [Self; 6] = [Self::Monitor, Self::Safety, Self::Clipping, Self::TxAuto, Self::TxLed, Self::TxLowCut];
    pub fn name(self) -> &'static str {
        match self {Self::Monitor=>"监听增益",Self::Safety=>"安全音轨",Self::Clipping=>"自动防爆音",Self::TxAuto=>"TX 自动关机",Self::TxLed=>"关闭 TX 指示灯",Self::TxLowCut=>"TX 低切"}
    }
    /// Only the exact verified receiver / firmware and a single matching TX.
    /// Broadcast commands are intentionally unavailable with multiple or unknown transmitters.
    pub fn supports(self, s: &crate::status::MicStatus) -> bool {
        let r = &s.receiver;
        if r.identity.product_name.as_deref()!=Some("DJI Mic Mini 2") ||
            r.identity.firmware.as_deref()!=Some("02.03.17.00") || !self.read(s).is_some_and(|v| self.payload(v).is_some()) {return false;}
        let tx=s.connected_transmitters();
        tx.len()==1 && tx[0].identity.product_name.as_deref()==Some("DJI Mic Mini 2") &&
             tx[0].identity.firmware.as_deref()==Some("02.03.17.00")
    }
    pub fn payload(self, value: i8) -> Option<Vec<u8>> {
        let (idx, id, val) = match self {
            Self::Monitor if (-12..=12).contains(&value) => (0u32, 0x26u16, value as u8),
            Self::Safety if (0..=1).contains(&value) => (0, 0x21, value as u8),
            Self::Clipping if (0..=1).contains(&value) => (0, 0x1e, value as u8),
            Self::TxAuto if (0..=1).contains(&value) => (0xffff, 0x10, value as u8),
            Self::TxLed if (0..=1).contains(&value) => (0xffff, 0x0a, value as u8 * 2),
            Self::TxLowCut if (0..=1).contains(&value) => (0xffff, 0x03, value as u8),
            _ => return None,
        };
        let mut bytes = vec![2]; bytes.extend(idx.to_le_bytes());
        bytes.extend(id.to_le_bytes()); bytes.extend([1,val]);
        Some(bytes)
    }
    pub fn read(self, s: &crate::status::MicStatus) -> Option<i8> {
        let r=&s.receiver;
        match self {
            Self::Monitor => r.monitor_raw,
            Self::Safety => r.rx_options.map(|x|((x&0x40)!=0) as i8),
            Self::Clipping => r.rx_options.map(|x|((x&0x10)!=0) as i8),
            _ => {
                let tx=s.connected_transmitters();
                if tx.len()!=1 {return None;}
                let [b6,_,b9,_]=tx[0].extra_flags?;
                Some(match self { Self::TxLed=>(b6&2!=0) as i8,Self::TxAuto=>(b6&0x10!=0) as i8,Self::TxLowCut=>(b9&0x20!=0) as i8,_=>unreachable!() })
            }
        }
    }
}
/// Individual address only, restricted to the tested receiver/firmware and a
/// single compatible online transmitter. TX2 addressing is covered in simulation.
pub fn supports_voice_tone(s:&crate::status::MicStatus, slot:i32) -> bool {
    let r=&s.receiver;
    let tx=s.connected_transmitters();
    matches!(slot,1|2) && r.identity.product_name.as_deref()==Some("DJI Mic Mini 2") &&
    r.identity.firmware.as_deref()==Some("02.03.17.00") && tx.len()==1 &&
    tx[0].index==slot && tx[0].identity.firmware.as_deref()==Some("02.03.17.00") &&
    tx[0].voice_tone().is_some()
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MicCommand {
    /// General `0x00/0x01` get version (read-only).
    GetVersion,
    /// `0x5B/0x12` get wireless-mic capability (read-only). `id` 0 = all, 5 = channel modes, 6 = gain.
    GetCapability {
        id: u16,
    },
    /// `0x5B/0x01` set RX channel mode (V2 format, index 0). Verified: mono and stereo.
    SetChannel(ChannelMode),
    Auto(bool),
    Extra(Extra, i8),
    VoiceTone { slot: i32, mode: u8 },
    /// `0x5B/0x01` set RX gain in dB (V2 format, TLV 0x0039, index 0). Range from capabilities.
    SetReceiverGain {
        db: i32,
    },
}

impl MicCommand {
    pub fn is_write(&self) -> bool {
        matches!(
            self,
            Self::Auto(_) | Self::SetChannel(_) | Self::SetReceiverGain { .. } | Self::Extra(..) | Self::VoiceTone { .. }
        )
    }

    pub fn command_set(&self) -> u8 {
        match self {
            Self::GetVersion => 0x00,
            Self::GetCapability { .. }
            | Self::Auto(_) | Self::Extra(..) | Self::VoiceTone { .. }
            | Self::SetChannel(_)
            | Self::SetReceiverGain { .. } => 0x5B,
        }
    }

    pub fn command_id(&self) -> u8 {
        match self {
            Self::GetVersion => 0x01,
            Self::GetCapability { .. } => 0x12,
            Self::Auto(_) | Self::Extra(..) | Self::VoiceTone { .. } | Self::SetChannel(_) | Self::SetReceiverGain { .. } => 0x01,
        }
    }

    /// Payload bytes, or `None` if the arguments are outside the verified allowlist.
    pub fn payload(&self) -> Option<Vec<u8>> {
        match *self {
            Self::GetVersion => Some(Vec::new()),
            Self::GetCapability { id } => {
                Some(vec![0, 0, 0, 0, (id & 0xff) as u8, (id >> 8) as u8])
            }
            Self::SetChannel(mode) => matches!(mode, ChannelMode::Mono | ChannelMode::Stereo)
                .then(|| tlv_set(0x0008, mode.raw())),
            Self::Extra(option,value) => option.payload(value),
            Self::VoiceTone { slot, mode } if matches!(slot,1|2) && mode<=2 => {
                let mut payload=vec![2];
                payload.extend((slot as u32).to_le_bytes());
                payload.extend(0x29u16.to_le_bytes());
                payload.extend([1,mode]);
                Some(payload)
            }
            Self::VoiceTone { .. } => None,
            Self::Auto(on) => Some(tlv_set(0x0010, on as u8)),
            Self::SetReceiverGain { db } => {
                matches!(db, -12 | -6 | 0 | 6 | 12).then(|| tlv_set(0x0039, db as i8 as u8))
            }
        }
    }

    /// The request frame, or `None` outside the allowlist.
    pub(crate) fn frame(&self, sequence: u16) -> Option<DumlFrame> {
        Some(DumlFrame {
            sender: ADDRESS_APP,
            receiver: ADDRESS_RECEIVER,
            sequence,
            command_type: 0x40,
            command_set: self.command_set(),
            command_id: self.command_id(),
            payload: self.payload()?,
        })
    }
}

/// `set_wireless_mic_params` V2 body: `02 | index u32 LE (0 = RX) | TLV id u16 LE | 01 | value`.
/// The older V1 body (`00 00 …`) makes the Mobile RX drop off USB and must not be used.
fn tlv_set(id: u16, value: u8) -> Vec<u8> {
    vec![
        0x02,
        0x00,
        0x00,
        0x00,
        0x00,
        (id & 0xff) as u8,
        (id >> 8) as u8,
        0x01,
        value,
    ]
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MicCapability {
    pub id: u16,
    pub value: Vec<u8>,
}

impl MicCapability {
    /// For range capabilities (e.g. gain): min, max as signed 32-bit values.
    pub fn range(&self) -> Option<RangeInclusive<i32>> {
        if self.value.len() < 8 {
            return None;
        }
        let lo = u32_le(&self.value, 0) as i32;
        let hi = u32_le(&self.value, 4) as i32;
        (lo <= hi).then_some(lo..=hi)
    }

    pub fn step(&self) -> Option<i32> {
        (self.value.len() >= 12).then(|| u32_le(&self.value, 8) as i32)
    }
}

/// Capabilities per device index (0 = RX, 1/2 = TX).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct MicCapabilities {
    pub devices: BTreeMap<i64, BTreeMap<u16, MicCapability>>,
}

impl MicCapabilities {
    pub const CHANNEL_MODES_ID: u16 = 0x05;
    pub const GAIN_ID: u16 = 0x06;

    /// Response layout: `total u16 | (index u32 | len u16 | items)…`; item: `id u16 | len u8 | value`.
    pub fn parse(p: &[u8]) -> Option<Self> {
        if p.len() < 2 {
            return None;
        }
        let mut caps = Self::default();
        let mut i = 2;
        while i + 6 <= p.len() {
            let index = u32_le(p, i) as i64;
            let length = p[i + 4] as usize | (p[i + 5] as usize) << 8;
            let mut j = i + 6;
            let end = p.len().min(j + length);
            let mut items = BTreeMap::new();
            while j + 3 <= end {
                let id = p[j] as u16 | (p[j + 1] as u16) << 8;
                let item_length = p[j + 2] as usize;
                let value_end = end.min(j + 3 + item_length);
                items.insert(
                    id,
                    MicCapability {
                        id,
                        value: p[j + 3..value_end].to_vec(),
                    },
                );
                j += 3 + item_length;
            }
            caps.devices.insert(index, items);
            i = end;
        }
        Some(caps)
    }

    fn receiver(&self, id: u16) -> Option<&MicCapability> {
        self.devices.get(&0)?.get(&id)
    }

    pub fn receiver_gain_range(&self) -> Option<RangeInclusive<i32>> {
        self.receiver(Self::GAIN_ID)?.range()
    }

    pub fn receiver_gain_step(&self) -> Option<i32> {
        self.receiver(Self::GAIN_ID)?.step()
    }

    pub fn receiver_channel_mode_mask(&self) -> Option<u8> {
        self.receiver(Self::CHANNEL_MODES_ID)?
            .value
            .first()
            .copied()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::duml::tests::bytes;

    #[test]
    fn voice_tone_is_individual_address_and_three_modes_only() {
        for slot in [1,2] {for mode in 0..=2 {
            assert_eq!(MicCommand::VoiceTone{slot,mode}.payload(),Some(vec![2,slot as u8,0,0,0,0x29,0,1,mode]));
        }}
        assert_eq!(MicCommand::VoiceTone{slot:0,mode:1}.payload(),None);
        assert_eq!(MicCommand::VoiceTone{slot:0xffff,mode:1}.payload(),None);
        assert_eq!(MicCommand::VoiceTone{slot:1,mode:3}.payload(),None);
    }

    #[test]
    fn voice_tone_read_and_write_gate_follow_the_individual_node() {
        use crate::status::{MicStatus,TransmitterStatus};
        let mut s=MicStatus::new();
        s.receiver.identity.product_name=Some("DJI Mic Mini 2".into());
        s.receiver.identity.firmware=Some("02.03.17.00".into());
        s.receiver.connected_transmitters.insert(2);
        let mut t=TransmitterStatus::new(2);
        t.identity.product_name=Some("DJI Mic Mini 2".into());t.identity.firmware=Some("02.03.17.00".into());
        for (bits,mode) in [(0,Some(0)),(0x40,Some(1)),(0x80,Some(2)),(0xc0,None)] {
            t.extra_flags=Some([0,0,bits,0]);s.transmitters.insert(2,t.clone());
            assert_eq!(s.transmitters[&2].voice_tone(),mode);
            assert_eq!(supports_voice_tone(&s,2),mode.is_some());
            assert!(!supports_voice_tone(&s,1));
        }
        s.transmitters.get_mut(&2).unwrap().extra_flags=Some([0,0,0,0]);
        s.receiver.connected_transmitters.insert(1);
        assert!(!supports_voice_tone(&s,2));
    }

    #[test]
    fn extra_options_only_use_the_verified_ids_and_encoders() {
        for (option, value, index, id, encoded) in [
            (Extra::Monitor,-1,0,0x26,255),(Extra::Monitor,12,0,0x26,12),
            (Extra::Safety,1,0,0x21,1),(Extra::Clipping,0,0,0x1e,0),
            (Extra::TxAuto,1,0xffff,0x10,1),(Extra::TxLed,1,0xffff,0x0a,2),
            (Extra::TxLed,0,0xffff,0x0a,0),(Extra::TxLowCut,1,0xffff,0x03,1)
        ] {
            let mut expected=vec![2];
            expected.extend((index as u32).to_le_bytes());
            expected.extend((id as u16).to_le_bytes());expected.extend([1,encoded]);
            assert_eq!(MicCommand::Extra(option,value).payload(),Some(expected));
        }
        assert_eq!(Extra::Monitor.payload(13),None);
        for option in Extra::ALL.into_iter().skip(1){assert_eq!(option.payload(2),None);}
    }

    #[test]
    fn encodes_verified_stereo_and_mono_commands() {
        // Sent to the hardware and acknowledged with result 0x00.
        let stereo = MicCommand::SetChannel(ChannelMode::Stereo)
            .frame(0xf936)
            .unwrap()
            .encoded();
        assert_eq!(
            stereo,
            bytes("55 16 04 fc 02 5a 36 f9 40 5b 01 02 00 00 00 00 08 00 01 02 58 2b")
        );
        let mono = MicCommand::SetChannel(ChannelMode::Mono)
            .frame(0x8a17)
            .unwrap()
            .encoded();
        assert_eq!(
            mono,
            bytes("55 16 04 fc 02 5a 17 8a 40 5b 01 02 00 00 00 00 08 00 01 00 c9 51")
        );
    }

    #[test]
    fn allowlist_refuses_unverified_values() {
        assert_eq!(
            MicCommand::SetChannel(ChannelMode::Other(1)).payload(),
            None
        );
        assert_eq!(MicCommand::SetReceiverGain { db: 5 }.payload(), None);
        assert_eq!(MicCommand::SetReceiverGain { db: 13 }.frame(1), None);
        assert_eq!(
            MicCommand::SetReceiverGain { db: -6 }.payload(),
            Some(vec![0x02, 0, 0, 0, 0, 0x39, 0x00, 0x01, 0xfa])
        );
    }

    #[test]
    fn every_command_matches_the_swift_encoder() {
        // Printed by Sources/LavdeckKit's MicCommand + DUMLFrame for the same sequence numbers.
        for (command, sequence, expected) in [
            (
                MicCommand::GetVersion,
                0x1234,
                "55 0d 04 33 02 5a 34 12 40 00 01 df 8e",
            ),
            (
                MicCommand::GetCapability { id: 0 },
                0x1235,
                "55 13 04 03 02 5a 35 12 40 5b 12 00 00 00 00 00 00 03 fc",
            ),
            (
                MicCommand::GetCapability { id: 6 },
                0x7fff,
                "55 13 04 03 02 5a ff 7f 40 5b 12 00 00 00 00 06 00 19 e8",
            ),
            (
                MicCommand::SetReceiverGain { db: 6 },
                0x0100,
                "55 16 04 fc 02 5a 00 01 40 5b 01 02 00 00 00 00 39 00 01 06 db 27",
            ),
            (
                MicCommand::SetReceiverGain { db: -12 },
                0x0101,
                "55 16 04 fc 02 5a 01 01 40 5b 01 02 00 00 00 00 39 00 01 f4 ac 8d",
            ),
            (
                MicCommand::SetReceiverGain { db: 12 },
                0x0102,
                "55 16 04 fc 02 5a 02 01 40 5b 01 02 00 00 00 00 39 00 01 0c 55 75",
            ),
        ] {
            assert_eq!(
                command.frame(sequence).unwrap().encoded(),
                bytes(expected),
                "{command:?}"
            );
        }
        assert!(
            !MicCommand::GetVersion.is_write()
                && MicCommand::SetChannel(ChannelMode::Mono).is_write()
        );
    }

    #[test]
    fn parses_capabilities() {
        let payload = bytes(
            "71 00 00 00 00 00 31 00 0d 00 01 01 06 00 0c f4 ff ff ff 0c 00 00 00 06 00 00 00 09 00 0c f4 ff ff ff 0c 00 \
             00 00 01 00 00 00 11 00 08 c8 00 00 00 00 00 00 00 05 00 01 07 01 00 00 00 17 00 02 00 08 42 49 0b 00 00 00 00 \
             00 03 00 01 03 04 00 01 05 12 00 01 01 02 00 00 00 17 00 02 00 08 42 49 0b 00 00 00 00 00 03 00 01 03 04 00 01 \
             05 12 00 01 01",
        );
        let caps = MicCapabilities::parse(&payload).unwrap();
        assert_eq!(caps.receiver_gain_range(), Some(-12..=12));
        assert_eq!(caps.receiver_gain_step(), Some(6));
        assert_eq!(caps.receiver_channel_mode_mask(), Some(0x07));
        assert_eq!(
            caps.devices[&1].keys().copied().collect::<Vec<_>>(),
            vec![0x02, 0x03, 0x04, 0x12]
        );
    }
}
