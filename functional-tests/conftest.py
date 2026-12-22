import os
import pathlib
import time
import urllib.request

import pytest
from selenium import webdriver

BASE_URL = os.getenv("BASE_URL", "http://web:5000")
SELENIUM_URL = os.getenv("SELENIUM_URL", "http://selenium:4444")
SHOTS = pathlib.Path(os.getenv("SCREENSHOT_DIR", "reports/screenshots"))


@pytest.fixture(scope="session", autouse=True)
def stack_ready():
    for url in (BASE_URL + "/", SELENIUM_URL + "/status"):
        for _ in range(60):
            try:
                urllib.request.urlopen(url, timeout=3)
                break
            except OSError:
                time.sleep(1)
        else:
            pytest.exit(f"{url} did not become ready", returncode=1)


@pytest.fixture
def browser():
    options = webdriver.ChromeOptions()
    options.add_argument("--window-size=1280,900")
    driver = webdriver.Remote(SELENIUM_URL, options=options)
    driver.implicitly_wait(5)
    yield driver
    driver.quit()


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item, call):
    """Save a screenshot whenever a browser test fails."""
    outcome = yield
    report = outcome.get_result()
    if report.when == "call" and report.failed and "browser" in item.funcargs:
        SHOTS.mkdir(parents=True, exist_ok=True)
        item.funcargs["browser"].save_screenshot(str(SHOTS / f"{item.name}.png"))
