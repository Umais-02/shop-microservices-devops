from locust import HttpUser, between, task


class Shopper(HttpUser):
    wait_time = between(0.2, 0.8)

    @task(9)
    def browse(self):
        self.client.get("/", name="browse")

    @task(1)
    def order(self):
        self.client.post("/buy", data={"product_id": 1, "quantity": 1}, name="order")
