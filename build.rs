fn main() {
    let mut page = std::fs::read_to_string("src/index.html").unwrap();
    println!("cargo:rerun-if-changed=src/index.html");
    page = page.replace("@MICDECK_VERSION@", env!("CARGO_PKG_VERSION"));
    for (file, mime) in [("Saira.ttf", "font/ttf")] {
        println!("cargo:rerun-if-changed=src/{file}");
        let output = std::process::Command::new("/usr/bin/base64")
            .args(["-i", &format!("src/{file}")])
            .output()
            .unwrap();
        assert!(output.status.success());
        let encoded = String::from_utf8(output.stdout).unwrap();
        page = page.replace(&format!("@{file}@"), &format!("data:{mime};base64,{}", encoded.trim()));
    }
    std::fs::write(std::path::PathBuf::from(std::env::var_os("OUT_DIR").unwrap()).join("index.html"), page).unwrap();

    let obj = format!("{}/ui.o", std::env::var("OUT_DIR").unwrap());
    assert!(
        std::process::Command::new("clang")
            .args(["-fobjc-arc", "-c", "src/ui.m", "-o", &obj])
            .status()
            .unwrap()
            .success()
    );
    println!("cargo:rerun-if-changed=src/Tray.m");
    println!("cargo:rerun-if-changed=src/ui.m");
    println!("cargo:rustc-link-arg={obj}");
    for f in ["Cocoa", "WebKit", "ServiceManagement"] {
        println!("cargo:rustc-link-lib=framework={f}");
    }
}
