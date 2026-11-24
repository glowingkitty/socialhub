use serde_json::{json, to_value};
use socialhub_signal_import::{read, Parser};

const SYNTHETIC: &str = r#"
{"chatItem":{"chatId":11,"dateSent":99,"incoming":{},"standardMessage":{"text":{"body":"NEVER-READ"}}}}
{"recipient":{"id":1,"contact":{"e164":"1 (202) 555-0101","aci":"FAKE-ACI","profileGivenName":"Old","nickname":"NEVER-READ"}}}
{"recipient":{"id":2,"contact":{"e164":12025550102,"aci":"fake-aci","pni":"fake-pni","registered":{},"systemGivenName":"  Dale","systemFamilyName":"Straße  Ember"}}}
{"recipient":{"id":3,"contact":{"pni":"fake-pni","systemGivenName":"Later","systemFamilyName":"Name"}}}
{"recipient":{"id":4,"contact":{"e164":"12025550104","profileGivenName":"DALE","profileFamilyName":"STRASSE   EMBER"}}}
{"recipient":{"id":5,"contact":{"e164":"12025550105","systemGivenName":"Dale"}}}
{"recipient":{"id":6,"contact":{"e164":"12025550106","systemGivenName":"Dale"}}}
{"recipient":{"id":7,"contact":{"e164":"12025550107","systemGivenName":"No Chat"}}}
{"recipient":{"id":8,"contact":{"e164":"02025550108","systemGivenName":"Invalid"}}}
{"recipient":{"id":9,"contact":{"e164":"12025550109","nickname":"NEVER-READ"}}}
{"recipient":{"id":10,"group":{"title":"NEVER-READ"}}}
{"recipient":{"id":11,"self":{}}}
{"recipient":{"id":12,"distributionList":{}}}
{"recipient":{"id":13,"releaseNotes":{}}}
{"chat":{"id":"11","recipientId":3,"title":"NEVER-READ"}}
{"chat":{"id":12,"recipientId":4}}
{"chat":{"id":13,"recipientId":5}}
{"chat":{"id":14,"recipientId":6}}
{"chatItem":{"dateSent":999,"chatId":12,"directionless":{},"StandardMessage":{"text":{"body":"NEVER-READ"}}}}
{"chatItem":{"chatId":12,"dateSent":"101","outgoing":{},"StandardMessage":{"text":{"body":"NEVER-READ"}}}}
{"chatItem":{"chatId":12,"dateSent":201,"unrelated":{},"incoming":{}}}
{"chatItem":{"chatId":14,"dateSent":75,"incoming":true}}
{"chatItem":{"chatId":13,"dateSent":900,"unknown":true}}
bad row
"#;

#[test]
fn projects_merges_filters_and_sorts_across_byte_boundaries() {
    let expected = json!({
      "counts": {
        "contacts": 3, "recipients": 13, "ignoredRecipients": 4, "skippedLines": 1,
        "missingNameOrPhone": 2, "withoutDirectChat": 1
      },
      "contacts": [
        {"name":"Dale Straße Ember","phones":["+12025550102","+12025550104"],"lastContact":101,
          "signalLinks":["https://signal.me/#p/+12025550102","https://signal.me/#p/+12025550104"]},
        {"name":"Dale","phones":["+12025550106"],"lastContact":75,"signalLinks":["https://signal.me/#p/+12025550106"]},
        {"name":"Dale","phones":["+12025550105"],"lastContact":null,"signalLinks":["https://signal.me/#p/+12025550105"]}
      ]
    });
    for size in [1, 2, 7, 64, SYNTHETIC.len()] {
        let mut parser = Parser::default();
        for chunk in SYNTHETIC.as_bytes().chunks(size) {
            parser.push(chunk).unwrap();
        }
        let value = to_value(parser.finish().unwrap()).unwrap();
        assert_eq!(value, expected);
        assert!(!value.to_string().contains("NEVER-READ"));
    }
}

#[test]
fn tracks_progress_and_accepts_crlf_and_a_final_line_without_newline() {
    let source = SYNTHETIC.trim().replace('\n', "\r\n");
    let mut bytes = 0;
    let result = read(source.as_bytes(), |loaded| {
        assert!(loaded > bytes);
        bytes = loaded;
    })
    .unwrap();
    assert_eq!(bytes, source.len() as u64);
    assert_eq!(result.contacts.len(), 3);
}

#[test]
fn invalid_file_error_never_echoes_input() {
    let error = read(r#"{"text":"NEVER-READ"}"#.as_bytes(), |_| {})
        .err()
        .expect("not a Signal export");
    assert!(!error.to_string().contains("NEVER-READ"));
}
