from conftest import BASE_URL
from selenium.webdriver.common.by import By


def buy(browser, product_id, quantity):
    browser.get(BASE_URL)
    card = browser.find_element(By.CSS_SELECTOR, f".product[data-id='{product_id}']")
    field = card.find_element(By.NAME, "quantity")
    field.clear()
    field.send_keys(str(quantity))
    card.find_element(By.TAG_NAME, "button").click()


def stock(browser, product_id):
    text = browser.find_element(By.CSS_SELECTOR, f".product[data-id='{product_id}'] .stock").text
    return int(text.split()[0])


def test_catalogue_is_shown(browser):
    browser.get(BASE_URL)
    assert "Desk Supply Shop" in browser.title
    assert len(browser.find_elements(By.CLASS_NAME, "product")) == 4


def test_order_workflow(browser):
    browser.get(BASE_URL)
    before = stock(browser, 1)
    buy(browser, 1, 2)
    assert "2 x Mechanical Keyboard" in browser.find_element(By.ID, "message").text
    assert "Mechanical Keyboard" in browser.find_element(By.CSS_SELECTOR, "#orders tbody tr").text
    assert stock(browser, 1) == before - 2


def test_out_of_stock_is_refused(browser):
    buy(browser, 4, 1)
    assert "not enough stock" in browser.find_element(By.ID, "error").text


def test_orders_survive_reload(browser):
    buy(browser, 2, 1)
    browser.get(BASE_URL)
    assert "Wireless Mouse" in browser.find_element(By.ID, "orders").text
