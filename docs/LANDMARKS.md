# Landmarks and heights

Every named place in Heliora, where it is, and where the numbers come from. Latitude is positive north. Longitude runs from 0° to 360° east.

## Sources

- **Places beyond Earth:** centre points, diameters and names from the [Gazetteer of Planetary Nomenclature](https://planetarynames.wr.usgs.gov/), kept by the USGS Astrogeology Science Center for the International Astronomical Union. The gazetteer is in the public domain.
- **Places on Earth:** commonly published coordinates.
- **Earth's heights:** ETOPO 2022, 60 arc-second ice surface, NOAA National Centers for Environmental Information. Public domain.
- **Mars's heights:** MOLA MEGDR, NASA Goddard Space Flight Center and the Planetary Data System. Public domain.
- **The Moon's heights:** LOLA LDEM, NASA Goddard Space Flight Center and the Planetary Data System. Public domain.

`scripts/make_relief.py` turns the three height sets into the maps in `Resources/Relief`.

## What is measured and what is made

Earth, Mars and the Moon use measured heights down to 10 km (Earth), 10.6 km (Mars) and 5.3 km (the Moon) for each map point. Finer hills, craters and stones are made by the app. On every other world the named landforms stand at their real places and sizes, and the ground between them is made to look like that world. Depths and heights of landforms are rounded from published values, and some are estimates.

## Notes on names

- Charon's Mordor Macula and Serenity Chasma are informal names from the New Horizons team. They are not in the gazetteer.
- The gazetteer writes Titan's Shangri-La as "Shangri La".
- Tranquility Base is the Apollo 11 landing site.

## Places

| World | Place | Kind | Latitude | Longitude E | Size (km) |
| --- | --- | --- | ---: | ---: | ---: |
| Mercury | Caloris Planitia | Basin | 31.65 | 161.98 | 1500 |
| Mercury | Discovery Rupes | Ridge | -54.70 | 322.76 | 412 |
| Mercury | Hokusai | Crater | 57.84 | 16.65 | 114 |
| Mercury | Rembrandt | Basin | -32.89 | 87.87 | 716 |
| Venus | Maxwell Montes | Mountain | 65.20 | 3.30 | 797 |
| Venus | Maat Mons | Volcano | 0.50 | 194.60 | 395 |
| Venus | Mead | Crater | 12.50 | 57.20 | 270 |
| Venus | Alpha Regio | Region | -25.50 | 0.30 | 1897 |
| Earth | Mount Everest | Mountain | 27.99 | 86.92 | 40 |
| Earth | Grand Canyon | Canyon | 36.10 | 247.90 | 446 |
| Earth | Mauna Kea | Volcano | 19.82 | 204.53 | 60 |
| Earth | Sahara | Region | 23.40 | 13.00 | 4800 |
| Earth | Amazon Basin | Region | -3.50 | 297.00 | 3000 |
| Moon | Tranquility Base | Site | 0.67 | 23.47 | 1 |
| Moon | Tycho | Crater | -43.30 | 348.78 | 85 |
| Moon | Copernicus | Crater | 9.62 | 339.92 | 96 |
| Moon | Shackleton | Crater | -89.67 | 129.78 | 21 |
| Moon | Montes Apenninus | Mountain | 19.87 | 0.03 | 600 |
| Mars | Olympus Mons | Volcano | 18.65 | 226.20 | 610 |
| Mars | Valles Marineris | Canyon | -10.52 | 287.46 | 3761 |
| Mars | Gale | Crater | -5.37 | 137.81 | 154 |
| Mars | Hellas Planitia | Basin | -42.43 | 70.50 | 2299 |
| Mars | Planum Boreum | Ice | 87.32 | 54.96 | 1100 |
| Pluto | Sputnik Planitia | Plain | 19.51 | 178.69 | 1492 |
| Pluto | Tenzing Montes | Mountain | -15.61 | 177.38 | 283 |
| Pluto | Wright Mons | Volcano | -21.36 | 173.24 | 165 |
| Ceres | Occator | Crater | 19.82 | 239.34 | 92 |
| Ceres | Ahuna Mons | Mountain | -10.48 | 316.20 | 20 |
| Vesta | Rheasilvia | Basin | -71.95 | 86.30 | 450 |
| Vesta | Marcia | Crater | 8.98 | 339.55 | 68 |
| Phobos | Stickney | Crater | 1.00 | 311.00 | 9 |
| Deimos | Swift | Crater | 12.50 | 1.80 | 1 |
| Io | Loki Patera | Volcano | 13.01 | 51.21 | 227 |
| Io | Pele | Volcano | -18.71 | 104.72 | 30 |
| Io | Tvashtar Paterae | Volcano | 62.76 | 236.47 | 305 |
| Io | Boösaule Montes | Mountain | -3.75 | 90.89 | 540 |
| Europa | Conamara Chaos | Chaos | 9.70 | 87.30 | 144 |
| Europa | Pwyll | Crater | -25.20 | 88.60 | 45 |
| Europa | Agenor Linea | Ridge | -43.80 | 146.50 | 1496 |
| Ganymede | Galileo Regio | Region | 45.00 | 233.00 | 4439 |
| Ganymede | Osiris | Crater | -38.00 | 193.69 | 107 |
| Callisto | Valhalla | Basin | 14.70 | 304.00 | 3000 |
| Callisto | Asgard | Basin | 32.20 | 220.10 | 1400 |
| Mimas | Herschel | Crater | -1.38 | 248.24 | 139 |
| Enceladus | Baghdad Sulcus | Ice | -86.91 | 129.46 | 176 |
| Enceladus | Damascus Sulcus | Ice | -80.59 | 74.13 | 125 |
| Enceladus | Cairo Sulcus | Ice | -81.62 | 205.52 | 165 |
| Enceladus | Alexandria Sulcus | Ice | -75.63 | 222.44 | 111 |
| Tethys | Odysseus | Crater | 32.82 | 231.11 | 445 |
| Tethys | Ithaca Chasma | Canyon | -14.00 | 353.90 | 1219 |
| Dione | Padua Chasmata | Canyon | 17.70 | 112.83 | 1025 |
| Dione | Evander | Basin | -57.00 | 215.00 | 350 |
| Rhea | Inktomi | Crater | -14.10 | 247.90 | 47 |
| Rhea | Tirawa | Basin | 34.20 | 208.30 | 360 |
| Titan | Kraken Mare | Sea | 68.00 | 50.00 | 1170 |
| Titan | Ligeia Mare | Sea | 79.70 | 112.10 | 500 |
| Titan | Punga Mare | Sea | 85.10 | 20.30 | 380 |
| Titan | Shangri-La | Region | -10.00 | 195.00 | 2000 |
| Titan | Xanadu | Region | -15.00 | 260.00 | 3400 |
| Iapetus | Toledo Montes | Ridge | 0.00 | 224.00 | 1100 |
| Iapetus | Cassini Regio | Region | -28.10 | 267.40 | 1400 |
| Miranda | Verona Rupes | Ridge | -18.30 | 347.80 | 116 |
| Miranda | Inverness Corona | Region | -66.90 | 325.70 | 234 |
| Ariel | Kachina Chasmata | Canyon | -33.70 | 246.00 | 622 |
| Ariel | Domovoy | Crater | -71.50 | 339.70 | 71 |
| Umbriel | Wunda | Crater | -7.90 | 273.60 | 131 |
| Titania | Messina Chasmata | Canyon | -33.30 | 335.00 | 1492 |
| Titania | Gertrude | Crater | -15.80 | 287.10 | 326 |
| Oberon | Hamlet | Crater | -46.10 | 44.40 | 206 |
| Oberon | Mommur Chasma | Canyon | -16.30 | 323.50 | 537 |
| Triton | Hili | Ice | -57.00 | 35.00 | 90 |
| Triton | Bubembe Regio | Region | 18.00 | 335.00 | 900 |
| Charon | Mordor Macula | Region | 82.00 | 350.00 | 450 |
| Charon | Serenity Chasma | Canyon | 24.00 | 10.00 | 700 |
