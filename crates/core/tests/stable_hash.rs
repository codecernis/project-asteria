use asteria_core::stable_hash::stable_hash;

#[test]
fn stable_hash_is_the_same_every_run() {
    assert_eq!(stable_hash(""), 0xcbf2_9ce4_8422_2325);
    assert_eq!(stable_hash("a"), 0xaf63_dc4c_8601_ec8c);
    assert_eq!(stable_hash("lord-of-the-mysteries-b6587d"), stable_hash("lord-of-the-mysteries-b6587d"));
    assert_ne!(stable_hash("a"), stable_hash("b"));
}
