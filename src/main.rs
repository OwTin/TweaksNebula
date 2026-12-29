#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::{
    fs,
    net::TcpListener,
    os::windows::process::CommandExt,
    path::PathBuf,
    process::{Child, Command},
    thread,
    time::Duration,
};

use tao::{
    event::{Event, WindowEvent},
    event_loop::{ControlFlow, EventLoop},
    window::WindowBuilder,
};
use wry::WebViewBuilder;

const CREATE_NO_WINDOW: u32 = 0x0800_0000;
const INDEX_HTML: &str = include_str!("index.html");
const SERVER_PS1: &str = include_str!("server.ps1");

fn pick_free_port() -> u16 {
    let listener = TcpListener::bind("127.0.0.1:0").expect("No se pudo reservar un puerto local");
    listener.local_addr().unwrap().port()
}

fn prepare_runtime_dir() -> std::io::Result<PathBuf> {
    let dir = std::env::temp_dir().join("TweaksNebula");
    fs::create_dir_all(&dir)?;
    fs::write(dir.join("index.html"), INDEX_HTML)?;
    fs::write(dir.join("server.ps1"), SERVER_PS1)?;
    Ok(dir)
}

fn start_backend(dir: &PathBuf, port: u16) -> std::io::Result<Child> {
    let script = dir.join("server.ps1");
    Command::new("powershell.exe")
        .args([
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            &script.to_string_lossy(),
            "-Port",
            &port.to_string(),
            "-NoBrowser",
        ])
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
}

fn wait_for_server(port: u16) {
    let addr = format!("127.0.0.1:{port}");
    for _ in 0..50 {
        if std::net::TcpStream::connect(&addr).is_ok() {
            return;
        }
        thread::sleep(Duration::from_millis(120));
    }
}

fn main() -> wry::Result<()> {
    let dir = prepare_runtime_dir().expect("No se pudo preparar el directorio temporal");
    let port = pick_free_port();
    let mut server = start_backend(&dir, port).expect("No se pudo iniciar el motor PowerShell");

    wait_for_server(port);
    let url = format!("http://127.0.0.1:{port}/");

    let event_loop = EventLoop::new();
    let window = WindowBuilder::new()
        .with_title("TweaksNebula")
        .with_inner_size(tao::dpi::LogicalSize::new(1120.0, 740.0))
        .with_min_inner_size(tao::dpi::LogicalSize::new(720.0, 500.0))
        .build(&event_loop)
        .expect("No se pudo crear la ventana");

    let _webview = WebViewBuilder::new()
        .with_url(&url)
        .with_devtools(cfg!(debug_assertions))
        .build(&window)?;

    event_loop.run(move |event, _, control_flow| {
        *control_flow = ControlFlow::Wait;
        if let Event::WindowEvent {
            event: WindowEvent::CloseRequested,
            ..
        } = event
        {
            let _ = server.kill();
            *control_flow = ControlFlow::Exit;
        }
    });
}
