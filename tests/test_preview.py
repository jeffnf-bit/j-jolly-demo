import os
import threading
import unittest
from http.server import ThreadingHTTPServer
from playwright.sync_api import sync_playwright
from dev.serve import Preview


class PreviewTest(unittest.TestCase):
    def test_browser(self):
        with ThreadingHTTPServer(("127.0.0.1", 0), Preview) as server, sync_playwright() as pw:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            self.addCleanup(server.shutdown)
            browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM") or None)
            for width in (375, 768, 1440):
                with self.subTest(width=width):
                    page = browser.new_page(viewport={"width": width, "height": 900})
                    errors = []
                    page.on("pageerror", lambda e: errors.append(str(e)))
                    page.route("https://**/*", lambda route: route.abort())
                    page.goto(f"http://127.0.0.1:{server.server_port}/")
                    for i in range(6):
                        page.evaluate("demoHome()")
                        page.locator(".service-tile").nth(i).click()
                        self.assertGreater(page.locator(".service-selection button").count(), 0)
                    page.evaluate("demoHome()")
                    page.get_by_role("button", name="Inizia a lavorare vicino a te").click()
                    steps = page.locator("#jj-worker-application fieldset")
                    self.assertEqual(steps.count(), 3)
                    page.get_by_role("button", name="Continua").click()
                    self.assertTrue(steps.nth(0).is_visible())
                    for label, value in [("Nome e cognome", "Test Fixture"), ("Data di nascita", "1990-01-01"), ("Telefono", "0000000000"), ("Email", "fixture@example.invalid"), ("Indirizzo di residenza", "Via Test"), ("Città", "Test"), ("CAP", "00000")]:
                        steps.first.get_by_label(label, exact=True).fill(value)
                    page.get_by_role("button", name="Continua").click()
                    steps.nth(1).get_by_label("Servizi offerti").select_option(label="Pulizie")
                    page.get_by_role("button", name="Continua").click()
                    self.assertTrue(steps.nth(2).is_visible())
                    page.get_by_role("button", name="Indietro", exact=True).click()
                    self.assertEqual(steps.nth(1).locator("select").input_value(), "Pulizie")
                    self.assertTrue(page.locator("input[type=file]").first.is_disabled())
                    page.evaluate("S.user={id:'fixture'}; S.view='profile'; render()")
                    self.assertTrue(page.get_by_role("button", name="Esci").is_visible())
                    self.assertEqual(errors, [])
                    page.close()
            browser.close()
            server.shutdown()
