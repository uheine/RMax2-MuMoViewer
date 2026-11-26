//! Spike: Liest die Lagesensoren der Rokid Max 2 (04d2:2002) über HID
//! und zeigt die aufintegrierte Kopfdrehung live an.
//! Paketaufbau (Typ 17) wie in ar-drivers/rokid.rs (CombinedPacket).
use std::time::{Duration, Instant};

fn f32_at(b: &[u8], o: usize) -> f32 { f32::from_le_bytes(b[o..o+4].try_into().unwrap()) }
fn vec_at(b: &[u8], o: usize) -> [f32; 3] { [f32_at(b, o), f32_at(b, o+4), f32_at(b, o+8)] }

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let secs: u64 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(20);
    let api = hidapi::HidApi::new()?;
    let dev = api.device_list()
        .find(|d| d.vendor_id()==0x04d2 && d.product_id()==0x2002 && d.interface_number()==2)
        .ok_or("Rokid Max 2 (Interface 2) nicht gefunden")?
        .open_device(&api)?;

    let mut buf = [0u8; 64];
    let (mut ang, mut last_ts, mut n) = ([0f64; 3], None::<u64>, 0u64);
    let (mut gyro_max, mut acc_sum) = (0f32, 0f64);
    let start = Instant::now();
    let mut next_print = Duration::ZERO;
    println!("Brille aufsetzen, dann Enter drücken. Danach {} s lang Kopf drehen, nicken und neigen.", secs);
    std::io::stdin().read_line(&mut String::new())?;
    let start = Instant::now();
    let mut next_print = Duration::ZERO;
    while start.elapsed() < Duration::from_secs(secs) {
        if dev.read_timeout(&mut buf, 250)? < 45 || buf[0] != 17 { continue; }
        let ts = u64::from_le_bytes(buf[1..9].try_into().unwrap()); // Nanosekunden
        let acc = vec_at(&buf, 9);
        let gyro = vec_at(&buf, 21); // rad/s
        if let Some(prev) = last_ts {
            let dt = ts.saturating_sub(prev) as f64 / 1e9;
            if dt > 0.0 && dt < 0.1 { for i in 0..3 { ang[i] += gyro[i] as f64 * dt; } }
        }
        last_ts = Some(ts);
        n += 1;
        gyro_max = gyro_max.max(gyro.iter().map(|g| g.abs()).fold(0.0, f32::max));
        acc_sum += (acc.iter().map(|a| a*a).sum::<f32>()).sqrt() as f64;
        if start.elapsed() >= next_print {
            next_print += Duration::from_millis(200);
            let d: Vec<f64> = ang.iter().map(|a| a.to_degrees()).collect();
            println!("Achse X {:7.1}°  Y {:7.1}°  Z {:7.1}°   Gyro {:6.2} {:6.2} {:6.2} rad/s",
                d[0], d[1], d[2], gyro[0], gyro[1], gyro[2]);
        }
    }
    let el = start.elapsed().as_secs_f64();
    println!("\n{} Pakete in {:.1} s = {:.0} Hz", n, el, n as f64 / el);
    println!("Mittlere Beschleunigung {:.2} m/s² (Erde: 9,81)", acc_sum / n.max(1) as f64);
    println!("Größte Drehrate {:.2} rad/s = {:.0}°/s", gyro_max, gyro_max.to_degrees());
    Ok(())
}
