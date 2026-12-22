"""Screenshots of the running app and monitoring, taken from inside the server."""
import os
import time

from selenium import webdriver

ip = os.environ["CLUSTER_IP"]
pages = {
    "application": f"http://{ip}:30080/",
    "prometheus-targets": f"http://{ip}:30090/targets",
    "grafana-dashboard": f"http://{ip}:30030/d/shop?orgId=1&from=now-30m&to=now&kiosk",
}
options = webdriver.ChromeOptions()
options.add_argument("--window-size=1600,1150")
for _ in range(60):
    try:
        driver = webdriver.Remote("http://shots:4444", options=options)
        break
    except Exception:
        time.sleep(1)
for name, url in pages.items():
    driver.get(url)
    time.sleep(12 if "grafana" in name else 4)
    driver.save_screenshot(f"evidence/{name}.png")
driver.quit()
