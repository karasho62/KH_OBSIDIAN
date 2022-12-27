import requests, csv, concurrent.futures, json, datetime
from requests.exceptions import RequestException
from selenium import webdriver
from bs4 import BeautifulSoup
from time import sleep, strftime
from selenium.webdriver.common.by import By
from selenium.webdriver.support.wait import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC


def get_page(url, headers):
    try:
        response = requests.get(url, headers=headers)
        if response.status_code == 200:
            return response
        return response.status_code
    except RequestException:
        return "RequestException"


def 美聯():
    csv_fields = ['floor_level', 'net_area', 'area', 'provided_area', 'net_area_over_area',
                  'price', 'price_over_area', 'price_over_net_area', 'price_hos', 'price_hos_over_net_area',
                  'bedroom', 'sitting_room', 'flat', 'region', 'subregion',
                  'district', 'sm_district', 'combined_district', 'int_district', 'int_sm_district',
                  'lux_district', 'estate', 'block', 'address', 'first_op_date',
                  'years', 'misc', 'url', 'hos', 'tenancy',
                  'valuation']
    csv_name = "美聯.csv"
    with open(csv_name, 'w', newline='', encoding='utf-8-sig') as csvfile:
        csvwriter = csv.writer(csvfile)
        csvwriter.writerow(csv_fields)

        for index in range(1, 100):
            url = "https://data.midland.com.hk/search/v2/properties?ad=true&hash=true&lang=zh-hk&currency=HKD&unit=feet&search_behavior=normal&tx_type=S&sort=net_ft_price&page=" + str(
                index) + "&limit=100"
            headers = {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/108.0.0.0 Safari/537.36',
                "Authorization": "Bearer eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.eyJndWlkIjoibXItMjAyMi0xMi0yMi13cFZnVi1rbjFwNzVKNEhITWkwekgzamlrRy0wMjJ3UFR3QmRaem12My1vOFREbUdhczRaeGJKVk9MNDdvdFFEYm5hMXV0UC1JSSIsImlhdCI6MTY3MTcwNDQ4MywiaXNzIjoiZGF0YS5taWRsYW5kLmNvbS5oayJ9.oSuIxLFV_3D1wynJBKhoFz-vHh7xBwsfBz4Bq6HZ2wuPXql4vVxms679QQ62Dm9TgoboAo9LqGO-yYAMC9VAgHokLeDNRSx3AL1Y4oKNkViH71D2utrOB8yP5Pq_oiQAe1KUoe8Mz-vZPfvaIcq8zjoQWyxZSUFYOzhkS8PELvb-n1l9muiObi1SEgxPqr8yYNjHJ6KFu9DPehL23Gd3W9ctpOVRiW0YQ9gc6VMXJ7Xk8HDdDDLHsSkiwXxf3iWaUJsP-vI1mV0uiI3_cSwTfXycYd3-uh5JAIYyyaz9Q4eD1hXY4pbajymdPamK9vQQERrXvkmCSPDdSvdiaGRi_aKzrgKxJJzqM31kZNueK1eVqyJ4gzlGY1vghuwKjMvU7PJzhid0DYqLmLWjM0dPate92U2DIs0mdSbyYuXdcWsLcquyc87dl-LNk1m3dF2WWweYrNzPDQCfKq8jhIx8h6eX63JGreKvK6LBv_zc583Qhow6pCZeLM0pIgfGLM78_8_V1x0SZZNZ1PTIclVEas6gfOauuLUm-hwzAgbJb1YF3_MVhLCs0YLlqljMJMhU13Tg5uAK5w28U3j_ufnaG4gyw82rn2prTTrP_U5oR2B4vBOCtgF91k9nGC0-8hW5kSveQwHu5Kny9oWs99T5dxCQF4_78OM4HTYDa1p0uIY"
            }
            response = get_page(url, headers)
            response_json = response.json()["result"]
            print(index)
            for content in response_json:
                if "serial_no" in content:
                    try:
                        樓齡 = int(datetime.date.today().year) - int(
                            get_key_value(content, "building", "first_op_date")[0:4])
                    except:
                        print("冇樓齡 : " + content["url_desc"])
                        樓齡 = 0
                    data_details = {
                        "floor_level": str(get_key_value(content, "floor_level", "name")),
                        "net_area": str(content["net_area"]),
                        "area": str(content["area"]),
                        "provided_area": str(get_key_value(content, "provided_area", "")),
                        "net_area_over_area": str(get_key_value(content, "net_area_over_area", "")),
                        "price": str(content["price"]),
                        "price_over_area": str(get_key_value(content, "price_over_area", "")),
                        "price_over_net_area": str(get_key_value(content, "price_over_net_area", "")),
                        "price_hos": str(content["price_hos"]),
                        "price_hos_over_net_area": str(get_key_value(content, "price_hos_over_net_area", "")),
                        "bedroom": str(get_key_value(content, "bedroom", "")),
                        "sitting_room": str(get_key_value(content, "sitting_room", "")),
                        "flat": str(get_key_value(content, "flat", "")),
                        "region": str(content["region"]["name"]),
                        "subregion": str(content["subregion"]["name"]),
                        "district": str(content["district"]["name"]),
                        "sm_district": str(content["sm_district"]["name"]),
                        "combined_district": str(content["combined_district"]["name"]),
                        "int_district": str(content["int_district"]["name"]),
                        "int_sm_district": str(content["int_sm_district"]["name"]),
                        "lux_district": str(content["lux_district"]["name"]),
                        "estate": str(content["estate"]["name"]),
                        "block": str(content["building"]["name"]),
                        "address": str(get_key_value(content, "building", "address")),
                        "first_op_date": str(get_key_value(content, "building", "first_op_date")),
                        "years": str(樓齡),
                        "misc": str(get_key_value(content, "misc", "sell")) + str(
                            get_key_value(content, "facilityGroup", "")),
                        "url": str(content["url_desc"]),
                        "hos": str(get_key_value(content, "hos", "")),
                        "tenancy": str(get_key_value(content, "tenancy", "")),
                        "valuation": str(get_key_value(content, "valuation", "")),
                    }
                    csv_arr = []
                    for key in data_details:
                        csv_arr.append(data_details[key])
                    csvwriter.writerow(csv_arr)


def get_key_value(json_data, key_name1, key_name2):
    try:
        if key_name1 in json_data:
            if key_name2 != "" and key_name2 in json_data[key_name1]:
                return json_data[key_name1][key_name2]
            return json_data[key_name1]
        else:
            return ""
    except Exception:
        print("Exception:" + str(Exception))
        return ""


if __name__ == '__main__':
    美聯()
