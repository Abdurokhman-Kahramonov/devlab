from app import app


def client():
    app.config.update(TESTING=True)
    return app.test_client()


def test_root():
    r = client().get("/")
    assert r.status_code == 200
    assert r.get_data(as_text=True).startswith("Hello from py-hello on ")


def test_health():
    r = client().get("/health")
    assert r.status_code == 200
    assert r.get_json() == {"status": "UP"}


def test_unknown_path_is_404():
    assert client().get("/nope").status_code == 404
