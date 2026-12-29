fn main() {
    #[cfg(target_os = "windows")]
    {
        let mut res = winres::WindowsResource::new();
        res.set_icon("nebula.ico");
        res.set("ProductName", "TweaksNebula");
        res.set("FileDescription", "TweaksNebula — Tweaks y optimización para Windows");
        let _ = res.compile();
    }
}
