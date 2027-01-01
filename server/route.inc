# Include inside the HTTPS server. The upstream is accessible only from loopback.
location = /railweft/v1/account {
    if ($request_method != POST) { return 405; }
    if ($args != "") { return 400; }
    access_log off;
    client_max_body_size 24k;
    client_body_buffer_size 26k;
    client_body_timeout 10s;
    limit_req zone=railweft_api burst=12 nodelay;
    limit_req_status 429;
    proxy_pass_request_headers off;
    proxy_set_header Content-Type $content_type;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header Host localhost;
    proxy_connect_timeout 2s;
    proxy_read_timeout 12s;
    proxy_pass http://127.0.0.1:17481;
}
location = /railweft/v1/status {
    if ($request_method != GET) { return 405; }
    access_log off;
    limit_req zone=railweft_api burst=5 nodelay;
    proxy_pass_request_headers off;
    proxy_set_header Host localhost;
    proxy_pass http://127.0.0.1:17481;
}
# The dispatch listener serves only the current, public player view.
location = /railweft/v1/dispatch {
    if ($request_method != GET) { return 405; }
    if ($args != "") { return 400; }
    access_log off;
    client_max_body_size 1k;
    limit_req zone=railweft_api burst=8 nodelay;
    limit_req_status 429;
    proxy_pass_request_headers off;
    proxy_pass_request_body off;
    proxy_set_header Content-Length "";
    proxy_set_header Host localhost;
    proxy_connect_timeout 2s;
    proxy_read_timeout 5s;
    proxy_pass http://127.0.0.1:17483;
}
