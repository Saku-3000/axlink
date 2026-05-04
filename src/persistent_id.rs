// Manages a device-stable ID for the AxLink Client app.
// ID is stored in HKLM\SOFTWARE\AxiomLab\AxLink\PersistentID.
// The WiX installer does NOT manage this key, so it survives uninstall/reinstall.

#[cfg(target_os = "windows")]
pub fn get_or_create_persistent_id() -> Option<String> {
    use winreg::enums::*;
    use winreg::RegKey;

    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    let key_path = r"SOFTWARE\AxiomLab\AxLink";

    if let Ok(key) = hklm.open_subkey(key_path) {
        if let Ok(id) = key.get_value::<String, _>("PersistentID") {
            if !id.is_empty() {
                return Some(id);
            }
        }
    }

    let new_id = uuid::Uuid::new_v4().to_string().replace('-', "").to_uppercase();
    let new_id = format!("{}", &new_id[..9]);

    if let Ok((key, _)) = hklm.create_subkey(key_path) {
        if key.set_value("PersistentID", &new_id).is_ok() {
            return Some(new_id);
        }
    }

    None
}

#[cfg(not(target_os = "windows"))]
pub fn get_or_create_persistent_id() -> Option<String> {
    None
}
