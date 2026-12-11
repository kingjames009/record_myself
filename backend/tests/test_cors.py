async def test_cors_preflight_allows_localhost(client):
    resp = await client.options(
        "/api/v1/entries",
        headers={
            "Origin": "http://localhost:1234",
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "authorization,content-type",
        },
    )
    assert resp.status_code == 200
    assert resp.headers["access-control-allow-origin"] == "*"
