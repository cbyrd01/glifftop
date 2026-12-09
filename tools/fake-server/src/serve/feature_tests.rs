//! Features: what a server echoes, and `lock-state`'s Locks in the input scenario.

use super::tests::{ack, client, decoded, hello, input, options, sent, try_options};
use super::*;

/// A server lists only the features it has: a client may offer more, never fewer.
#[test]
fn hello_may_offer_features_the_server_lacks() {
    let input = client(&[hello(&["lock-state"]), ack(1), ack(2), ClientMsg::Bye]);
    assert!(run(&options(&["input"]), input, Vec::new()).is_ok());
    let input = client(&[hello(&[]), ack(1), ack(2), ClientMsg::Bye]);
    let error = run(&options(&["input", "--feature", "lock-state"]), input, Vec::new()).unwrap_err();
    assert!(error.contains("lock-state"), "{error}");
}

#[test]
fn input_echoes_the_features_it_is_given() {
    let input = client(&[hello(&["lock-state"]), ack(1), ack(2), ClientMsg::Bye]);
    let mut out = Vec::new();
    run(&options(&["input", "--feature", "lock-state"]), input, &mut out).unwrap();
    let Some(ServerMsg::HelloAck { features, .. }) = decoded(&sent(out)).into_iter().next() else {
        panic!("no HelloAck first");
    };
    assert_eq!(features, ["lock-state"]);
}

/// The input scenario listing `lock-state`, with `args` after it.
fn input_with_locks(args: &[&str], messages: &[ClientMsg]) -> Result<(), String> {
    let script = [&[hello(&["lock-state"]), ack(1), ack(2)], messages].concat();
    let all = [&["input", "--feature", "lock-state"], args].concat();
    run(&options(&all), client(&script), Vec::new())
}

fn locks() -> ClientMsg {
    ClientMsg::Locks { caps: true, num: true }
}

#[test]
fn locks_to_a_server_without_the_feature_fail() {
    let error = input(&["input"], &[locks(), ClientMsg::Bye]).unwrap_err();
    assert!(error.contains("Locks"), "{error}");
}

#[test]
fn locks_before_input_are_counted() {
    let motion = ClientMsg::PointerMotion { x: 1.0, y: 1.0 };
    assert!(input_with_locks(&["--expect-locks", "2"], &[locks(), locks(), motion.clone(), ClientMsg::Bye]).is_ok());
    let error = input_with_locks(&["--expect-locks", "2"], &[locks(), motion, locks(), ClientMsg::Bye]).unwrap_err();
    assert!(error.contains("Locks"), "{error}");
    assert!(try_options(&["stream", "--expect-locks", "1"]).is_err());
}
