//! E2B microbenchmark of two in-memory bucket retrieval transports.
//! rustc -O scripts/bench/contact-discovery.rs -o /tmp/contact-discovery-bench
use std::{
    hint::black_box,
    io::{self, Read},
    time::{Duration, Instant},
};

const ENTRY_BYTES: usize = 64;
const BUCKET_ENTRIES: usize = 160;
const BUCKET_BYTES: usize = ENTRY_BYTES * BUCKET_ENTRIES;
const CONTACT_BUCKETS: usize = 24;
const PREFIX_DECOYS: usize = 24;

fn main() -> io::Result<()> {
    let ticks_per_second = String::from_utf8(
        std::process::Command::new("getconf")
            .arg("CLK_TCK")
            .output()?
            .stdout,
    )
    .unwrap()
    .trim()
    .parse::<f64>()
    .unwrap();
    println!("opt_ins,protocol,buckets,client_batch_queries,server_cpu_ms_per_batch,body_upload_bytes,body_download_bytes");
    for (users, buckets) in [(10_000, 128), (100_000, 1024)] {
        let mut random = io::BufReader::new(std::fs::File::open("/dev/urandom")?);
        let mut database = vec![vec![0; BUCKET_BYTES]; buckets];
        let mut occupancy = vec![0; buckets];
        for _ in 0..users {
            let mut selector = [0; 2];
            random.read_exact(&mut selector)?;
            let index = usize::from(u16::from_le_bytes(selector)) % buckets;
            let start = occupancy[index] * ENTRY_BYTES;
            random.read_exact(&mut database[index][start..start + ENTRY_BYTES])?;
            occupancy[index] += 1;
        }
        // Fill padding with random bytes so the payload does not assume compression.
        for (bucket, used) in database.iter_mut().zip(occupancy) {
            random.read_exact(&mut bucket[used * ENTRY_BYTES..])?;
        }
        let indices: Vec<_> = (0..CONTACT_BUCKETS + PREFIX_DECOYS)
            .map(|index| (index * 53 + 7) % buckets)
            .collect();
        let mut prefix_response = vec![0; indices.len() * BUCKET_BYTES];
        let prefix_request: Vec<_> = indices
            .iter()
            .flat_map(|&index| (index as u16).to_be_bytes())
            .collect();
        let prefix_cpu = cpu_per_batch(ticks_per_second, || {
            prefix_reply(
                black_box(&database),
                black_box(&prefix_request),
                &mut prefix_response,
            );
            black_box(&prefix_response);
        })?;
        println!(
            "{users},prefix,{buckets},{},{prefix_cpu:.4},{},{}",
            indices.len(),
            prefix_request.len(),
            prefix_response.len()
        );

        // Each replica gets an independent-looking bit vector. Only XORing both
        // masks yields the requested one-hot index. The replicas must not collude.
        let mut shares = Vec::new();
        let mut first_reply = vec![0; BUCKET_BYTES];
        let mut second_reply = vec![0; BUCKET_BYTES];
        for &index in &indices[..CONTACT_BUCKETS] {
            let mut left = vec![0; buckets.div_ceil(8)];
            random.read_exact(&mut left)?;
            let mut right = left.clone();
            right[index / 8] ^= 1 << (index % 8);
            pir_reply(&database, &left, &mut first_reply);
            pir_reply(&database, &right, &mut second_reply);
            assert!(first_reply
                .iter()
                .zip(&second_reply)
                .zip(&database[index])
                .all(|((&left, &right), &entry)| left ^ right == entry));
            shares.push((left, right));
        }
        let pir_cpu = cpu_per_batch(ticks_per_second, || {
            for (left, right) in black_box(&shares) {
                pir_reply(black_box(&database), left, &mut first_reply);
                pir_reply(black_box(&database), right, &mut second_reply);
                black_box((&first_reply, &second_reply));
            }
        })?;
        let sent = shares
            .iter()
            .map(|(left, right)| left.len() + right.len())
            .sum::<usize>();
        println!(
            "{users},two_server_xor_pir,{buckets},{CONTACT_BUCKETS},{pir_cpu:.4},{sent},{}",
            CONTACT_BUCKETS * (first_reply.len() + second_reply.len())
        );
    }
    Ok(())
}

fn prefix_reply(database: &[Vec<u8>], request: &[u8], reply: &mut [u8]) {
    for (selector, output) in request
        .chunks_exact(2)
        .zip(reply.chunks_exact_mut(BUCKET_BYTES))
    {
        let index = usize::from(u16::from_be_bytes([selector[0], selector[1]]));
        output.copy_from_slice(&database[index]);
    }
}

fn pir_reply(database: &[Vec<u8>], mask: &[u8], reply: &mut [u8]) {
    reply.fill(0);
    for (index, bucket) in database.iter().enumerate() {
        if mask[index / 8] & (1 << (index % 8)) != 0 {
            for (output, byte) in reply.iter_mut().zip(bucket) {
                *output ^= byte;
            }
        }
    }
}

fn cpu_per_batch(ticks_per_second: f64, mut batch: impl FnMut()) -> io::Result<f64> {
    let start = Instant::now();
    let before = cpu_ticks()?;
    let mut batches = 0;
    while start.elapsed() < Duration::from_secs(2) {
        batch();
        batches += 1;
    }
    Ok((cpu_ticks()? - before) as f64 * 1000.0 / (ticks_per_second * f64::from(batches)))
}

fn cpu_ticks() -> io::Result<u64> {
    let stat = std::fs::read_to_string("/proc/self/stat")?;
    let fields = stat.rsplit_once(')').unwrap().1.split_whitespace();
    // Field 3 starts the tail. User CPU is field 14 and system CPU is field 15.
    Ok(fields
        .skip(11)
        .take(2)
        .map(|value| value.parse::<u64>().unwrap())
        .sum())
}
